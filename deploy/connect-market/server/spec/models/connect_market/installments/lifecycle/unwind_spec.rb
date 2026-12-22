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
end
