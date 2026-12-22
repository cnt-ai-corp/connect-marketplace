require_relative 'lifecycle_context'

# A return of an installment purchase after the goods went out. The refund is
# made by the ordinary refund workflow; the gateway decides the outcome.
RSpec.describe 'Returning goods bought on an installment' do
  include_context 'installment lifecycle'

  let(:session) { paid_contract }
  let(:payment) { order.payments.find_by!(payment_method: gateway) }
  let(:operation) { operation_of(session) }
  let(:operation_id) { operation.operation_id }

  before do
    session
    # The buyer has paid and the gateway has completed the contract.
    operation.update!(state: 'completed')
    client.set(operation_id, state: 'completed')
    order.update_columns(status: 'placed', completed_at: Time.current)
    order.rebuild_fulfillments! if order.fulfillments.empty?
    order.reload
    # Installment money is taken only after handover, so the refund path needs a completed payment.
    payment.update_columns(status: 'completed')
  end

  def handed_over!
    operation.update!(handed_over_at: Time.current, handover_confirmed_at: Time.current)
  end

  def return_refund(amount: nil)
    Spree.refund_create_workflow.call(payment:, amount:, refunder: nil)
  end

  def refunds = Spree::Refund.where(payment_id: payment.id)

  def return_calls = client.calls.select { |call| call.first == :return_goods }

  def message(key) = I18n.t("connect_market.installments.errors.#{key}")

  describe 'a return after the handover is confirmed' do
    it 'asks the gateway once with the contract key, never cancels, and leaves the refund requested' do
      handed_over!

      result = return_refund

      expect(result).to be_success
      expect(result.value.status).to eq('requested')
      expect(return_calls).to eq([[:return_goods, operation_id, "#{operation_id}-return"]])
      expect(client.calls.map(&:first)).not_to include(:cancel)
      expect(operation.reload.state).to eq('completed')
    end

    it 'refuses a partial return' do
      handed_over!

      result = return_refund(amount: payment.amount.to_d / 2)

      expect(result).to be_failure
      expect(result.error.to_s).to include(message('whole_only'))
      expect(return_calls).to be_empty
    end

    it 'refuses a return until the handover is confirmed by the gateway' do
      operation.update!(handed_over_at: Time.current)

      result = return_refund

      expect(result).to be_failure
      expect(result.error.to_s).to include(message('return_not_ready'))
      expect(return_calls).to be_empty
      expect(refunds).to be_empty
    end

    it 'cancels the contract as before when the goods have not been handed over' do
      result = return_refund

      expect(result).to be_success
      expect(client.calls.map(&:first)).to include(:cancel)
      expect(return_calls).to be_empty
      expect(operation.reload.state).to eq('canceled')
    end

    it 'refuses a second return while the first one waits, and asks the gateway once' do
      handed_over!
      expect(return_refund).to be_success

      second = return_refund

      expect(second).to be_failure
      expect(return_calls.size).to eq(1)
    end
  end

  describe 'the outcome of a return without a webhook' do
    before { handed_over! }

    it 'completes the refund when the gateway reads returned, with no webhook' do
      return_refund
      client.set(operation_id, state: 'returned')

      ConnectMarket::Installments::ReconcileJob.perform_now

      expect(refunds.sole.status).to eq('completed')
      expect(operation.reload.state).to eq('returned')
      expect(order.reload.completed?).to be(true)
    end

    it 'keeps the refund requested while the gateway reads returning' do
      return_refund
      client.set(operation_id, state: 'returning')

      ConnectMarket::Installments::ReconcileJob.perform_now

      expect(refunds.sole.status).to eq('requested')
    end
  end

  describe 'a return the gateway did not answer' do
    before do
      handed_over!
      allow(client).to receive(:return_goods).and_raise(ConnectMarket::Installments::Client::Unavailable, 'down')
    end

    it 'records the refund as requested, since the request may have arrived' do
      result = return_refund

      expect(result).to be_success
      expect(refunds.sole.status).to eq('requested')
    end

    it 'completes the refund when the gateway later reads returned' do
      return_refund
      client.set(operation_id, state: 'returned')

      ConnectMarket::Installments::ReconcileJob.perform_now

      expect(refunds.sole.status).to eq('completed')
    end

    it 'fails the refund when the gateway later reads completed, and a new return uses the same key' do
      return_refund
      client.set(operation_id, state: 'completed')
      ConnectMarket::Installments::ReconcileJob.perform_now
      expect(refunds.sole.status).to eq('failed')

      allow(client).to receive(:return_goods).and_call_original
      result = return_refund

      expect(result).to be_success
      expect(return_calls).to eq([[:return_goods, operation_id, "#{operation_id}-return"]])
    end
  end

  describe 'a return the gateway refuses' do
    before { handed_over! }

    {
      busy: 'return_busy',
      payout_in_progress: 'return_payout',
      refused: 'return_refused'
    }.each do |outcome, key|
      it "shows the #{key} text for #{outcome} and records no refund" do
        client.return_result = outcome

        result = return_refund

        expect(result).to be_failure
        expect(result.error.to_s).to include(message(key))
        expect(refunds).to be_empty
      end
    end
  end

  describe 'a return started outside this system' do
    before { handed_over! }

    it 'makes one refund for a returned contract, asks the gateway nothing, and makes no second one' do
      client.set(operation_id, state: 'returned')

      ConnectMarket::Installments::Sync.call(session.reload)
      expect(refunds.count).to eq(1)
      expect(return_calls).to be_empty

      ConnectMarket::Installments::Sync.call(session.reload)
      expect(refunds.count).to eq(1)
    end
  end

  describe 'disconnecting the shop while a return is pending' do
    let(:platform) { instance_double(ConnectMarket::Installments::HttpClient, revoke_connection: nil) }

    # A live connection, used by the purchase and by the seller's account.
    def connect_shop!
      allow(ConnectMarket::Installments::Connection).to receive(:encryption_ready?).and_return(true)
      connection = ConnectMarket::Installments::Connection.create!(
        seller:, connection_id: 'cn_return', merchant_id: 'merchant-1', mode: 'live',
        api_key: 'key_return', webhook_secret: 'whsec_return'
      )
      operation.update!(installment_connection: connection)
      account.update!(current_connection: connection)
      connection
    end

    def disconnect_shop = ConnectMarket::Installments::ConnectShop.disconnect(seller:, platform:)

    it 'keeps the keys while the return is requested, and disconnects once it is returned' do
      connection = connect_shop!
      handed_over!
      expect(return_refund).to be_success
      expect(refunds.sole.status).to eq('requested')

      expect(disconnect_shop).to eq(:unfinished)
      expect(platform).not_to have_received(:revoke_connection)
      expect(connection.reload.active?).to be(true)

      client.set(operation_id, state: 'returned')
      ConnectMarket::Installments::ReconcileJob.perform_now

      expect(disconnect_shop).to eq(:disconnected)
      expect(platform).to have_received(:revoke_connection).with(connection.connection_id).once
    end

    it 'keeps the keys when the return request got no answer from the gateway' do
      connection = connect_shop!
      handed_over!
      allow(client).to receive(:return_goods).and_raise(ConnectMarket::Installments::Client::Unavailable, 'down')
      expect(return_refund).to be_success
      expect(refunds.sole.status).to eq('requested')

      expect(disconnect_shop).to eq(:unfinished)
      expect(platform).not_to have_received(:revoke_connection)
      expect(connection.reload.active?).to be(true)
    end

    it 'voids an unpaid payment when the returned contract is read, and asks the gateway nothing else' do
      handed_over!
      payment.update_columns(status: 'pending')
      client.set(operation_id, state: 'returned')

      ConnectMarket::Installments::Sync.call(session.reload)

      expect(payment.reload.status).to eq('void')
      expect(refunds).to be_empty
      expect(client.calls.map(&:first)).not_to include(:cancel, :return_goods)
    end

    it 'answers a void of a returned purchase with success, without asking the gateway to cancel' do
      operation.update!(state: 'returned')
      cancel_calls = -> { client.calls.count { |call| call.first == :cancel } }
      before_cancels = cancel_calls.call

      result = gateway.void(operation_id)

      expect(result).to be_success
      expect(cancel_calls.call).to eq(before_cancels)
    end
  end
end
