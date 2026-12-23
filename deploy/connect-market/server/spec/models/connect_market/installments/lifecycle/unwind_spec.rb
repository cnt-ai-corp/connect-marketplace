require_relative 'lifecycle_context'

RSpec.describe ConnectMarket::Installments::Unwind do
  include_context 'installment lifecycle'

  let(:session) { open_contract }
  let(:operation) { operation_of(session) }

  it 'marks the contract as refused to cancel and does not close it locally when the gateway refuses' do
    allow(client).to receive(:cancel).and_raise(ConnectMarket::Installments::Client::Refused, 'no')

    expect(described_class.call(session, reason: :paid_otherwise)).to eq(:refused)

    expect(operation.reload.attention).to eq('cancel_refused')
    expect(operation.state).to eq('open')
    expect(session.reload).not_to be_canceled
  end

  it 'reports a refused cancel once however often it runs' do
    client.cancel_result = :refused
    expect(Rails.error).to receive(:report).once

    2.times { described_class.call(session, reason: :paid_otherwise) }

    expect(operation.reload.attention).to eq('cancel_refused')
  end

  # The gateway's cancel takes effect at once, as in production.
  describe 'an order placed another way before the contract is signed' do
    let(:check) { create(:check_payment_method, store:) }

    before do
      allow(client).to receive(:cancel).and_wrap_original do |original, operation_id, **options|
        client.set(operation_id, state: 'canceled')
        original.call(operation_id, **options)
      end
      session
      order.payments.create!(payment_method: check, amount: order.total)
      expect(Spree.order_complete_workflow.call(order:)).to be_success
    end

    def down_payment(state:, claimed: nil)
      ConnectMarket::Installments::Client::DownPayment.new(
        amount_minor: 250_000, state:, expires_at: 72.hours.from_now, claimed_at: claimed, seller_url: nil
      )
    end

    def sign!(**attributes)
      client.set(operation.operation_id, state: 'signed', **attributes)
      ConnectMarket::Installments::Sync.call(session)
    end

    def cancel_calls
      client.calls.map(&:first).grep(:cancel)
    end

    it 'cancels the contract at the gateway and keeps the order' do
      sign!

      expect(cancel_calls).not_to be_empty
      expect(operation.reload.state).to eq('canceled')
      expect(order.reload.completed?).to be(true)
      expect(order.canceled?).to be(false)
    end

    it 'keeps the contract and the order while the buyer has handed the first payment over' do
      sign!(down_payment: down_payment(state: 'awaiting', claimed: 1.hour.ago))

      expect(cancel_calls).to be_empty
      expect(operation.reload.attention).to eq('paid_otherwise')
      expect(order.reload.canceled?).to be(false)
    end

    it 'reports a contract the buyer paid another way once, however often it syncs' do
      operation.update_column(:created_at, 2.days.ago)
      expect(Rails.error).to receive(:report).once.with(
        kind_of(ConnectMarket::Installments::Client::Error), hash_including(handled: true)
      )

      sign!(down_payment: down_payment(state: 'awaiting', claimed: 1.hour.ago))
      ConnectMarket::Installments::Sync.call(session)

      expect(operation.reload.attention).to eq('paid_otherwise')
    end

    it 'cancels the contract when the first payment was not received' do
      sign!(down_payment: down_payment(state: 'not_received'))

      expect(cancel_calls).not_to be_empty
      expect(operation.reload.state).to eq('canceled')
    end

    it 'keeps the completed contract and the order when the seller has the first payment' do
      client.set(operation.operation_id, state: 'completed', down_payment: down_payment(state: 'received'))
      ConnectMarket::Installments::Sync.call(session)

      expect(cancel_calls).to be_empty
      expect(operation.reload.attention).to eq('paid_otherwise')
      expect(order.reload.canceled?).to be(false)
    end
  end

  describe 'a signed contract whose order is placed by the gateway' do
    it 'places the order once, with one installment payment' do
      session = open_contract
      client.set(operation_of(session).operation_id, state: 'signed',
                 down_payment: ConnectMarket::Installments::Client::DownPayment.new(
                   amount_minor: 250_000, state: 'awaiting', expires_at: 72.hours.from_now,
                   claimed_at: 1.hour.ago, seller_url: nil
                 ))
      ConnectMarket::Installments::Sync.call(session)

      client.set(operation_of(session).operation_id, state: 'completed')
      ConnectMarket::Installments::Sync.call(session)

      expect(order.reload.completed?).to be(true)
      expect(order.payments.where(payment_method: gateway).count).to eq(1)
    end
  end

  describe 'a paid installment order whose contract is canceled' do
    it 'cancels the order, as before' do
      session = paid_contract
      order.update_columns(status: 'placed', completed_at: Time.current)
      order.rebuild_fulfillments! if order.fulfillments.empty?
      client.set(operation_of(session).operation_id, state: 'canceled')

      ConnectMarket::Installments::Sync.call(session)

      expect(order.reload.canceled?).to be(true)
    end
  end
end
