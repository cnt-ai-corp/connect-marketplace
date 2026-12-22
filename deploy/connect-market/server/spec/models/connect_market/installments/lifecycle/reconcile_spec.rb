require_relative 'lifecycle_context'

RSpec.describe ConnectMarket::Installments::ReconcileJob do
  include_context 'installment lifecycle'

  it 'places the order when the gateway completed the contract and no webhook came' do
    session = open_contract
    client.set(operation_of(session).operation_id, state: 'completed')

    described_class.perform_now

    expect(order.reload.completed?).to be(true)
  end

  it 'unwinds a contract whose order could not be placed for twenty minutes' do
    session = open_contract
    operation = operation_of(session)
    client.set(operation.operation_id, state: "completed")
    stock_level.set_count_on_hand(0)
    operation.update!(blocked_at: 21.minutes.ago)

    described_class.perform_now

    expect(client.calls.map(&:first)).to include(:cancel)
    expect(operation.reload.cancel_requested_at).to be_present
  end

  it 'unwinds a contract whose goods changed while the buyer was signing' do
    session = open_contract
    operation = operation_of(session)
    client.set(operation.operation_id, state: 'signed')
    order.line_items.first.update!(quantity: 2)

    described_class.perform_now

    expect(operation.reload.cancel_requested_at).to be_present
    expect(order.reload.completed?).to be(false)
  end

  it 'removes an abandoned seller-site draft a day after its contract ended, keeping the request' do
    site = ConnectMarket::SellerSites::Provision.call(seller:, domain: 'movlaev.example.test', code: 'movlaev')
    session = open_contract
    operation = operation_of(session)
    client.set(operation.operation_id, state: 'declined')
    operation.update!(state: 'declined')
    operation.update_column(:updated_at, 25.hours.ago)
    request = ConnectMarket::Installments::SiteRequest.create!(seller_site: site, key: 'ref-1', token: 'token-1',
                                                               order:, operation:)

    described_class.perform_now

    expect(Spree::Order.exists?(order.id)).to be(false)
    expect(operation.reload.state).to eq('declined')
    expect(request.reload.token).to eq('token-1')
  end

  it 'keeps a placed order and its contract' do
    session = open_contract
    operation = operation_of(session)
    operation.update!(state: 'declined')
    operation.update_column(:updated_at, 25.hours.ago)
    order.update_column(:completed_at, Time.current)
    ConnectMarket::Installments::SiteRequest.create!(seller_site: ConnectMarket::SellerSites::Provision.call(
      seller:, domain: 'movlaev.example.test', code: 'movlaev'
    ), key: 'ref-2', token: 'token-2', order:, operation:)

    described_class.perform_now

    expect(Spree::Order.exists?(order.id)).to be(true)
  end
end
