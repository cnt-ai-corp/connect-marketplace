require 'rails_helper'

RSpec.describe ConnectMarket::Installments::DownPayment do
  let!(:store) { create(:store, default: true).tap { |shop| create(:market, store: shop, currency: 'RUB') } }
  let(:seller) { create(:seller, :approved, store:) }
  let(:category) { create(:category, name: 'Phones') }
  let(:product) { create(:product, store:, seller:, categories: [category]).tap { |item| item.default_variant.set_price('RUB', BigDecimal('500')) } }
  let(:client) { FakeInstallmentsClient.new }
  let(:order) { create(:order_with_line_items, store:, currency: 'RUB', line_items_price: BigDecimal('500'), variants: [product.default_variant]) }
  let(:gateway) do
    ConnectMarket::Installments::Gateway.create!(store:, name: 'Рассрочка', active: false,
                                                 storefront_visible: true, capture_method: 'manual')
  end
  let(:session) { gateway.create_payment_session(order: order) }
  let(:operation_id) { session.external_id }
  let(:hold_calls) { [] }
  let(:unwind_calls) { [] }

  def down(state: 'awaiting', expires_in: 72.hours, claimed: nil, seller_url: nil)
    ConnectMarket::Installments::Client::DownPayment.new(
      amount_minor: 250_000, state:, expires_at: expires_in.from_now, claimed_at: claimed, seller_url:
    )
  end

  before do
    @audience_mode = ConnectMarket::Installments::Audience.mode
    ConnectMarket::Installments::Audience.mode = 'live'
    ENV['CONNECT_STOREFRONT_URL'] = 'https://market.example'
    ConnectMarket::Installments::Client.adapter = client
    allow(ConnectMarket::Installments::Hold).to receive(:extend) do |session, **options|
      hold_calls << [session, options]
      true
    end
    unwinds = unwind_calls
    stub_const('ConnectMarket::Installments::Unwind', Class.new { define_singleton_method(:call) { |session, reason:| unwinds << [session, reason] } })
    ConnectMarket::Installments::Account.create!(seller:, merchant_id: "merchant-#{SecureRandom.hex(6)}", status: 'approved', enabled: true)
    ConnectMarket::Installments::CategoryCode.create!(category:, code: 'electronics')
    session
  end

  after do
    ConnectMarket::Installments::Client.adapter = nil
    ConnectMarket::Installments::Audience.mode = @audience_mode
    ENV.delete('CONNECT_STOREFRONT_URL')
  end

  def sync!(state, down_payment: nil)
    client.set(operation_id, state:, down_payment:)
    ConnectMarket::Installments::Sync.call(session)
    session.reload
  end

  def operation
    ConnectMarket::Installments::Operation.find_by!(operation_id:)
  end

  describe 'a signed contract that waits for the down payment' do
    it 'stores the amount, state and dates, and keeps the order unplaced' do
      sync!('signed', down_payment: down(claimed: 1.hour.ago))

      expect(operation.down_payment_minor).to eq(250_000)
      expect(operation.down_payment_state).to eq('awaiting')
      expect(operation.down_payment_expires_at).to be_within(1.second).of(72.hours.from_now)
      expect(operation.down_payment_claimed_at).to be_within(1.second).of(1.hour.ago)
      expect(session.external_data['down_payment']).to include('amount' => 250_000, 'state' => 'awaiting')
      expect(session.status).to eq('processing')
      expect(session.owner.completed?).to be(false)
    end

    it 'keeps waiting when the seller answers not received' do
      sync!('signed', down_payment: down(state: 'not_received'))

      expect(operation).to be_waiting_for_down_payment
      expect(session.external_data['down_payment']).to include('state' => 'not_received')
      expect(hold_calls.last.last).to include(waiting: true)
    end

    it 'keeps the seller link out of the buyer data' do
      sync!('signed', down_payment: down(seller_url: 'https://seller.example.test/d/1'))

      expect(operation.down_payment_seller_url).to eq('https://seller.example.test/d/1')
      expect(session.external_data.to_s).not_to include('seller.example.test')
    end

    it 'removes the down payment from the buyer data once the gateway stops sending it' do
      sync!('signed', down_payment: down)
      sync!('signed')

      expect(session.external_data).not_to have_key('down_payment')
      expect(operation.down_payment_minor).to be_nil
    end

    it 'removes the down payment from the buyer data when the contract completes' do
      sync!('signed', down_payment: down)
      sync!('completed', down_payment: down)

      expect(session.external_data).not_to have_key('down_payment')
    end
  end

  describe 'the hold' do
    it 'asks for the waiting grace and the down payment deadline' do
      sync!('signed', down_payment: down(expires_in: 72.hours))

      _, options = hold_calls.last
      expect(options).to include(waiting: true)
      expect(options[:deadline]).to be_within(1.second).of(72.hours.from_now)
    end

    it 'asks for no waiting grace for an ordinary signed contract' do
      sync!('signed')

      _, options = hold_calls.last
      expect(options).to include(waiting: false, deadline: nil)
    end
  end

  describe 'the hold extension itself' do
    before { allow(ConnectMarket::Installments::Hold).to receive(:extend).and_call_original }

    let(:row) { Struct.new(:expires_at) { def update!(attributes) = self.expires_at = attributes[:expires_at] }.new(1.minute.from_now) }
    let(:holds) do
      Class.new do
        attr_reader :rows
        def initialize(rows) = @rows = rows
        def empty? = rows.empty?
        def expired = self
        def exists? = false
        def each(&) = rows.each(&)
      end.new([row])
    end

    before { allow(Spree::StockReservation).to receive(:for_order).and_return(holds) }

    it 'keeps a waiting contract held until its deadline plus two hours' do
      deadline = 72.hours.from_now
      ConnectMarket::Installments::Hold.extend(session, waiting: true, deadline:)

      expect(row.expires_at).to be >= deadline + 2.hours - 1.second
    end

    it 'keeps an ordinary signed contract held for the usual fifteen minutes' do
      ConnectMarket::Installments::Hold.extend(session)

      expect(row.expires_at).to be_within(5.seconds).of(session.expires_at + 15.minutes)
    end
  end

  describe 'a waiting contract whose session has expired' do
    it 'keeps the contract open and the hold extended while the gateway still waits' do
      session.update!(expires_at: 1.hour.ago)
      sync!('signed', down_payment: down(expires_in: 24.hours))

      expect(session.status).to eq('processing')
      expect(unwind_calls).to be_empty
      expect(hold_calls.last.last).to include(waiting: true)
    end
  end

  describe 'a contract canceled after the down payment was awaited' do
    it 'cancels the session and lets the cart take payment again' do
      sync!('signed', down_payment: down)
      sync!('canceled')

      expect(session.status).to eq('canceled')
      expect(session.owner.payment_sessions.where(status: 'processing')).to be_empty
    end
  end

  describe 'reconciliation' do
    def reconcile!
      operation.update!(last_checked_at: nil)
      ConnectMarket::Installments::ReconcileJob.perform_now
    end

    it 'does not undo a changed cart while the down payment is waiting' do
      sync!('signed', down_payment: down)
      allow(ConnectMarket::Installments::Fingerprint).to receive(:for).and_return('changed')
      reconcile!

      expect(unwind_calls.map(&:last)).not_to include(:changed)
    end

    it 'does not undo a changed cart once the seller has received the down payment' do
      client.set(operation_id, state: 'signed', down_payment: down(state: 'received'))
      allow(ConnectMarket::Installments::Fingerprint).to receive(:for).and_return('changed')
      reconcile!

      expect(unwind_calls.map(&:last)).not_to include(:changed)
    end

    it 'undoes a changed cart when the down payment is not requested' do
      client.set(operation_id, state: 'signed', down_payment: down(state: 'not_requested'))
      allow(ConnectMarket::Installments::Fingerprint).to receive(:for).and_return('changed')
      reconcile!

      expect(unwind_calls.map(&:last)).to include(:changed)
    end

    it 'still undoes a changed cart when nothing is waiting' do
      client.set(operation_id, state: 'signed')
      allow(ConnectMarket::Installments::Fingerprint).to receive(:for).and_return('changed')
      reconcile!

      expect(unwind_calls.map(&:last)).to include(:changed)
    end

    it 'reports nothing for a wait that is 48 hours old with a deadline in 24 hours' do
      sync!('signed', down_payment: down(expires_in: 24.hours))
      operation.update!(created_at: 48.hours.ago)
      reconcile!

      expect(operation.reload.attention).to be_nil
    end

    it 'flags a wait whose deadline passed more than a day ago' do
      sync!('signed', down_payment: down(expires_in: -2.days))
      operation.update!(created_at: 4.days.ago)
      reconcile!

      expect(operation.reload.attention).to eq('processing_too_long')
    end
  end
end
