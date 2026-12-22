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
  end
end
