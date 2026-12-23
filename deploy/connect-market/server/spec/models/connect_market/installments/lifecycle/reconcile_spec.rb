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

  it 'reports a refused contract once over three runs and leaves the contract as it was' do
    session = open_contract
    operation = operation_of(session)
    client.refuse_fetch!
    expect(Rails.error).to receive(:report).once.with(
      kind_of(ConnectMarket::Installments::Client::Error),
      hash_including(handled: true, source: 'connect_market.installments.reconcile')
    )

    3.times { described_class.perform_now }

    expect(operation.reload.attention).to eq('gateway_refused')
    expect(operation.state).to eq('open')
    expect(order.reload.completed?).to be(false)
  end

  it 'carries the second contract when the gateway refuses the first' do
    first = open_contract
    second_order = create(:order_with_line_items, store:, currency: 'RUB', line_items_price: BigDecimal('500'),
                                                  variants: [product.default_variant])
    second = open_contract(second_order)
    first_id = operation_of(first).operation_id
    allow(client).to receive(:fetch).and_wrap_original do |original, operation_id|
      raise ConnectMarket::Installments::Client::Refused, 'refused' if operation_id == first_id

      original.call(operation_id)
    end
    client.set(operation_of(second).operation_id, state: 'completed')

    described_class.perform_now

    expect(second_order.reload.completed?).to be(true)
    expect(operation_of(first).reload.attention).to eq('gateway_refused')
  end

  it 'places the order and clears the refusal once the gateway answers again' do
    session = open_contract
    operation = operation_of(session)
    client.refuse_fetch!
    described_class.perform_now
    expect(operation.reload.attention).to eq('gateway_refused')

    client.refuse_fetch!(false)
    client.set(operation.operation_id, state: 'completed')
    described_class.perform_now

    expect(order.reload.completed?).to be(true)
    expect(operation.reload.attention).to be_nil
  end

  it 'keeps an earlier problem on the contract and reports nothing new on a refusal' do
    session = open_contract
    operation = operation_of(session)
    operation.update!(attention: 'amount_mismatch')
    client.refuse_fetch!
    expect(Rails.error).not_to receive(:report)

    described_class.perform_now

    expect(operation.reload.attention).to eq('amount_mismatch')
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

  it 'reports an overdue first payment once, even when it is flagged long after the contract opened' do
    session = open_contract
    operation = operation_of(session)
    operation.update!(last_checked_at: 1.minute.ago)
    operation.update_column(:created_at, 5.days.ago)
    client.set(operation.operation_id, state: 'signed',
               down_payment: ConnectMarket::Installments::Client::DownPayment.new(
                 amount_minor: 250_000, state: 'awaiting', expires_at: 25.hours.ago, claimed_at: nil, seller_url: nil
               ))
    expect(Rails.error).to receive(:report).once.with(
      kind_of(ConnectMarket::Installments::Client::Error), hash_including(handled: true)
    )

    2.times { described_class.perform_now }

    expect(operation.reload.attention).to eq('processing_too_long')
  end
end
