require 'rails_helper'

RSpec.describe FakeInstallmentsClient do
  subject(:client) { described_class.new }

  let(:request) { { currency: 'RUB', amount_minor: 109_875, expires_in: 1800 } }

  it 'creates an open operation and records the call' do
    operation = client.create(request, idempotency_key: 'key-1')
    expect(operation.state).to eq('open')
    expect(operation.amount_minor).to eq(109_875)
    expect(client.fetch(operation.id)).to eq(operation)
    expect(client.calls.first).to eq([:create, request, 'key-1'])
  end

  it 'changes the state of an operation with set' do
    operation = client.create(request, idempotency_key: 'key-1')
    client.set(operation.id, state: 'signed')
    expect(client.fetch(operation.id).state).to eq('signed')
  end

  it 'returns the outcomes it was told to return' do
    client.cancel_result = :pending
    client.fulfill_result = :refused
    expect(client.cancel('op', idempotency_key: 'k')).to eq(:pending)
    expect(client.fulfill('op', idempotency_key: 'k')).to eq(:refused)
  end

  it 'raises Unavailable on every network call once it is down' do
    client.unavailable!
    expect { client.fetch('op') }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
    expect { client.create(request, idempotency_key: 'k') }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
  end

  it 'accepts an event with the valid signature header' do
    body = { id: 'evt-1', operation_id: 'op-1', occurred_at: '2026-12-22T10:00:00Z' }.to_json
    event = client.verify_event(body, { 'X-Test-Signature' => 'valid' })
    expect(event.id).to eq('evt-1')
    expect(event.operation_id).to eq('op-1')
    expect(event.occurred_at).to eq(Time.zone.parse('2026-12-22T10:00:00Z'))
  end

  it 'rejects an event without the valid signature' do
    expect { client.verify_event('{}', { 'X-Test-Signature' => 'wrong' }) }
      .to raise_error(ConnectMarket::Installments::Client::SignatureError)
  end
end

RSpec.describe ConnectMarket::Installments::Client do
  it 'raises NotImplementedError from every method of the base class' do
    base = described_class.new
    expect { base.create({}, idempotency_key: 'k') }.to raise_error(NotImplementedError)
    expect { base.fetch('op') }.to raise_error(NotImplementedError)
    expect { base.cancel('op', idempotency_key: 'k') }.to raise_error(NotImplementedError)
    expect { base.fulfill('op', idempotency_key: 'k') }.to raise_error(NotImplementedError)
    expect { base.verify_event('{}', {}) }.to raise_error(NotImplementedError)
  end

  it 'has no adapter by default' do
    expect(described_class.current).to be_nil
  end
end
