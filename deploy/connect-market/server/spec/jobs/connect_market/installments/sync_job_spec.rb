require 'rails_helper'
require_relative '../../../models/connect_market/installments/lifecycle/lifecycle_context'

RSpec.describe ConnectMarket::Installments::SyncJob do
  include_context 'installment lifecycle'
  include ActiveJob::TestHelper

  around do |example|
    previous = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :test
    example.run
  ensure
    ActiveJob::Base.queue_adapter = previous
  end

  it 'does not raise on a refusal, and records it while the contract stays as it was' do
    session = open_contract
    operation = operation_of(session)
    client.refuse_fetch!

    expect { described_class.perform_now(session.id) }.not_to raise_error

    expect(operation.reload.attention).to eq('gateway_refused')
    expect(operation.state).to eq('open')
    expect(session.reload.status).to eq('pending')
    expect(order.reload.completed?).to be(false)
  end

  it 'leaves no exception behind once the gateway is down for all five attempts' do
    session = open_contract
    attempts = 0
    allow(client).to receive(:fetch) do
      attempts += 1
      raise ConnectMarket::Installments::Client::Unavailable, 'gateway is down'
    end

    expect { perform_enqueued_jobs { described_class.perform_later(session.id) } }.not_to raise_error
    expect(attempts).to eq(5)
  end
end
