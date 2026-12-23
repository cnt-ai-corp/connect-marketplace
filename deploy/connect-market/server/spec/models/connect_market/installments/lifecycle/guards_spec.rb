require_relative 'lifecycle_context'

RSpec.describe 'Installment guards, through the real workflows' do
  include_context 'installment lifecycle'

  # A placed order: the state the cancel, refund and dispatch workflows expect.
  def place!(purchase = order)
    purchase.update_columns(status: 'placed', completed_at: Time.current)
    purchase.rebuild_fulfillments! if purchase.fulfillments.empty?
    purchase.reload
  end

  describe 'placing an order' do
    it 'refuses the order when the goods changed after the buyer signed' do
      session = paid_contract
      session.update!(status: 'processing')
      operation_of(session).update!(state: 'signed')
      order.line_items.first.update!(quantity: 2)

      result = Spree.order_complete_workflow.call(order:)

      expect(result).to be_failure
      expect(order.reload.completed?).to be(false)
    end

    it 'places an ordinary order without touching the gateway' do
      check = create(:check_payment_method, store:)
      order.payments.create!(payment_method: check, amount: order.total)

      result = Spree.order_complete_workflow.call(order:)

      expect(result).to be_success
      expect(client.calls).to be_empty
    end

    it 'refuses another way of paying while the signed contract is not paid for' do
      session = open_contract
      session.update!(status: 'processing')
      operation_of(session).update!(state: 'signed')
      check = create(:check_payment_method, store:)
      order.payments.create!(payment_method: check, amount: order.total)

      result = Spree.order_complete_workflow.call(order:)

      expect(result).to be_failure
      expect(result.error.to_s).to eq(I18n.t('connect_market.installments.errors.contract_signed'))
      expect(order.reload.completed?).to be(false)
    end

    it 'refuses another way of paying while the contract is in review' do
      session = open_contract
      session.update!(status: 'processing')
      operation_of(session).update!(state: 'review')
      check = create(:check_payment_method, store:)
      order.payments.create!(payment_method: check, amount: order.total)

      result = Spree.order_complete_workflow.call(order:)

      expect(result).to be_failure
      expect(order.reload.completed?).to be(false)
    end

    it 'places an order paid on delivery when the contract was canceled' do
      session = open_contract
      session.update!(status: 'canceled')
      operation_of(session).update!(state: 'canceled')
      check = create(:check_payment_method, store:)
      order.payments.create!(payment_method: check, amount: order.total)

      result = Spree.order_complete_workflow.call(order:)

      expect(result).to be_success
      expect(order.reload.completed?).to be(true)
    end
  end

  describe 'cancelling an order' do
    it 'refuses to cancel a contract the buyer has signed, and the order stays' do
      session = paid_contract
      client.set(operation_of(session).operation_id, state: 'signed', cancelable: false)
      place!

      result = Spree.order_cancel_workflow.call(order:)

      expect(result).to be_failure
      expect(order.reload.canceled?).to be(false)
    end

    it 'cancels while the contract is still cancelable' do
      paid_contract
      place!

      result = Spree.order_cancel_workflow.call(order:)

      expect(result).to be_success
      expect(order.reload.canceled?).to be(true)
    end

    it 'refuses while the gateway is unavailable' do
      paid_contract
      place!
      client.unavailable!

      result = Spree.order_cancel_workflow.call(order:)

      expect(result).to be_failure
      expect(order.reload.canceled?).to be(false)
    end

    it 'refuses when the gateway refuses the check' do
      paid_contract
      place!
      allow(client).to receive(:fetch).and_raise(ConnectMarket::Installments::Client::Refused, 'refused')

      result = Spree.order_cancel_workflow.call(order:)

      expect(result).to be_failure
      expect(order.reload.canceled?).to be(false)
    end

    it 'cancels an ordinary order without any call to the gateway' do
      check = create(:check_payment_method, store:)
      order.payments.create!(payment_method: check, amount: order.total)
      place!

      result = Spree.order_cancel_workflow.call(order:)

      expect(result).to be_success
      expect(client.calls).to be_empty
    end
  end

  describe 'shipping an order' do
    it 'holds the goods while the contract is not completed' do
      session = paid_contract
      client.set(operation_of(session).operation_id, state: 'signed')
      place!

      result = Spree.fulfillment_fulfill_workflow.call(fulfillment: order.fulfillments.first)

      expect(result).to be_failure
      expect(order.fulfillments.first.reload.fulfilled?).to be(false)
    end

    it 'ships once the contract is completed' do
      session = paid_contract
      client.set(operation_of(session).operation_id, state: 'completed')
      place!
      order.payments.find_by!(payment_method: gateway).update_columns(status: "pending")

      result = Spree.fulfillment_fulfill_workflow.call(fulfillment: order.fulfillments.first)

      expect(result).to be_success
    end

    it "holds the goods when the gateway refuses the check" do
      paid_contract
      place!
      allow(client).to receive(:fetch).and_raise(ConnectMarket::Installments::Client::Refused, "refused")

      result = Spree.fulfillment_fulfill_workflow.call(fulfillment: order.fulfillments.first)

      expect(result).to be_failure
      expect(order.fulfillments.first.reload.fulfilled?).to be(false)
    end

    it 'holds the goods while the gateway cannot answer' do
      paid_contract
      place!
      client.unavailable!

      result = Spree.fulfillment_fulfill_workflow.call(fulfillment: order.fulfillments.first)

      expect(result).to be_failure
    end

    it 'ships an ordinary order without any call to the gateway' do
      check = create(:check_payment_method, store:, capture_method: "manual")
      order.payments.create!(payment_method: check, amount: order.total, status: "pending")
      place!

      result = Spree.fulfillment_fulfill_workflow.call(fulfillment: order.fulfillments.first)

      expect(result).to be_success
      expect(client.calls).to be_empty
    end
  end

  describe 'refunding an installment payment' do
    let(:session) { paid_contract }
    let(:payment) { order.payments.find_by!(payment_method: gateway) }

    before do
      session
      place!
      # Installment money is taken only after handover, so the refund path needs a completed payment.
      payment.update_columns(status: 'completed')
    end

    it 'refuses a partial refund' do
      result = Spree.refund_create_workflow.call(payment:, amount: payment.amount.to_d / 2, refunder: nil)

      expect(result).to be_failure
    end

    it 'allows a whole refund before the goods were handed over' do
      result = Spree.refund_create_workflow.call(payment:, amount: payment.amount, refunder: nil)

      expect(result).to be_success
    end

    it 'refuses a refund until the gateway has confirmed the handover' do
      operation_of(session).update!(handed_over_at: Time.current)

      result = Spree.refund_create_workflow.call(payment:, amount: payment.amount, refunder: nil)

      expect(result).to be_failure
      expect(result.error.to_s).to include(I18n.t('connect_market.installments.errors.return_not_ready'))
    end

    # The shop was disconnected: its keys are gone, so the gateway cannot be asked.
    def disconnect_shop!
      allow(ConnectMarket::Installments::Connection).to receive(:encryption_ready?).and_return(true)
      connection = ConnectMarket::Installments::Connection.create!(
        seller:, connection_id: 'cn_guard', merchant_id: 'merchant-1', mode: 'live',
        api_key: 'key_guard', webhook_secret: 'whsec_guard'
      )
      operation_of(session).update!(installment_connection: connection)
      connection.update!(revoked_at: Time.current, api_key: nil, webhook_secret: nil)
    end

    it 'refuses a return of a disconnected shop, asks the gateway nothing and records no refund' do
      disconnect_shop!

      expect do
        result = Spree.refund_create_workflow.call(payment:, amount: payment.amount, refunder: nil)

        expect(result).to be_failure
        expect(result.error.to_s).to include(I18n.t('connect_market.installments.errors.return_disconnected'))
      end.not_to change { client.calls.size }
      expect(Spree::Refund.where(payment_id: payment.id)).to be_empty
    end

    %w[canceled returned].each do |state|
      it "lets a return pass for a disconnected shop when the contract is #{state}" do
        disconnect_shop!
        operation_of(session).update!(state:)

        result = Spree.refund_create_workflow.call(payment:, amount: payment.amount, refunder: nil)

        expect(result).to be_success
      end
    end
  end
end
