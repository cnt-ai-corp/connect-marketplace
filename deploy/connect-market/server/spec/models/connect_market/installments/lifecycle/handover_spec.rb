require_relative 'lifecycle_context'

RSpec.describe ConnectMarket::Installments::Handover do
  include_context 'installment lifecycle'

  let(:session) { open_contract }
  let(:operation) { operation_of(session) }
  let!(:payment) do
    order.payments.create!(payment_method: gateway, amount: order.total, response_code: operation.operation_id)
  end

  before { client.set(operation.operation_id, state: 'completed') }

  it 'sends one handover notice and takes the whole payment, however often it runs' do
    expect { 2.times { described_class.call(order) } }.not_to change(Spree::SellerTransfer, :count)

    expect(client.calls.count { |call| call.first == :fulfill }).to eq(1)
    expect(payment.reload).to be_completed
    expect(operation.reload.handover_confirmed_at).to be_present
  end

  it 'takes no payment and leaves the goods to be retried when the gateway refuses the handover' do
    client.fulfill_result = :refused

    described_class.call(order)

    expect(operation.reload.attention).to eq('handover_refused')
    expect(payment.reload).not_to be_completed
  end

  it 'marks the handover refused and takes no payment when the gateway raises a refusal' do
    allow(client).to receive(:fulfill).and_raise(ConnectMarket::Installments::Client::Refused, 'no')

    expect(described_class.call(order)).to eq(:refused)

    expect(operation.reload.attention).to eq('handover_refused')
    expect(payment.reload).not_to be_completed
  end

  it 'does not repeat the notice when the gateway cannot answer and the next run sends it' do
    client.unavailable!
    expect(described_class.call(order)).to eq(:pending)

    client.unavailable!
    client.instance_variable_set(:@unavailable, false)
    described_class.call(order)

    expect(client.calls.count { |call| call.first == :fulfill }).to eq(1)
  end
end
