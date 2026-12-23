require 'rails_helper'

# Fake encryption keys for specs only. The models encrypt the keys once they load.
ActiveRecord::Encryption.configure(primary_key: 'spec-only-not-a-secret', key_derivation_salt: 'spec-only-salt')

RSpec.describe ConnectMarket::Installments::HttpClient do
  let(:base) { 'https://installments.test' }
  let(:client) { described_class.new(api_url: base, platform_id: 'platform-test', platform_secret: 'platform-secret-test') }
  let(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store, name: 'Test seller') }
  # Runs before the lets below, which create records and need the stub.
  before do
    allow(ConnectMarket::Installments::Connection).to receive(:encryption_ready?).and_return(true)
  end

  let!(:connection) do
    ConnectMarket::Installments::Connection.create!(
      seller: seller, connection_id: 'cn_test', merchant_id: 'mer_test', mode: 'test',
      api_key: 'key_test', webhook_secret: 'whsec_test'
    )
  end
  let!(:account) do
    ConnectMarket::Installments::Account.create!(
      seller: seller, merchant_id: 'mer_test', status: 'approved', enabled: true, current_connection: connection
    )
  end
  let(:orders_url) { "#{base}/v1/merchant/orders" }
  let(:order_json) do
    { orderId: 'or_1', status: 'open', program: 'bnpl', amount: 2400000, currency: 'RUB',
      merchantReference: 'A-10482', pageUrl: 'https://pay.example.test/or_1',
      createdAt: '2027-01-01T10:00:00Z', expiresAt: '2027-01-01T10:30:00Z' }
  end
  let(:request_params) do
    { merchant_id: 'mer_test', currency: 'RUB', program: 'bnpl', amount_minor: 2400000, shipping_minor: 50_000, discount_minor: 0,
      order_reference: 'A-10482', return_url: 'https://shop.example.test/installment/result',
      items: [{ title: 'Куртка', category: 'clothing', quantity: 1, amount_minor: 2350000 }] }
  end

  def with_env(values)
    previous = values.keys.to_h { |key| [key, ENV.fetch(key, nil)] }
    values.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    yield
  ensure
    previous.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  def sign(secret, timestamp, body)
    OpenSSL::HMAC.hexdigest('SHA256', secret, "#{timestamp}.#{body}")
  end

  describe '.from_env and the address' do
    it 'is absent until all three settings are present' do
      with_env('CONNECT_INSTALLMENTS_API_URL' => base, 'CONNECT_INSTALLMENTS_PLATFORM_ID' => 'p',
               'CONNECT_INSTALLMENTS_PLATFORM_SECRET' => nil) do
        expect(described_class.from_env).to be_nil
      end
    end

    it 'is built when all three are present' do
      with_env('CONNECT_INSTALLMENTS_API_URL' => base, 'CONNECT_INSTALLMENTS_PLATFORM_ID' => 'p',
               'CONNECT_INSTALLMENTS_PLATFORM_SECRET' => 's') do
        expect(described_class.from_env).to be_a(described_class)
      end
    end

    it 'refuses an address that is not https' do
      expect do
        described_class.new(api_url: 'http://installments.test', platform_id: 'p', platform_secret: 's')
      end.to raise_error(ArgumentError)
    end

    ['http://installments.test', 'https://', 'not a url'].each do |bad_address|
      it "returns nil and logs once without the value for a bad address (#{bad_address.split(':').first})" do
        with_env('CONNECT_INSTALLMENTS_API_URL' => bad_address, 'CONNECT_INSTALLMENTS_PLATFORM_ID' => 'p',
                 'CONNECT_INSTALLMENTS_PLATFORM_SECRET' => 's') do
          expect(Rails.logger).to receive(:error).with('installments are not configured: bad API address').once
          expect(described_class.from_env).to be_nil
        end
      end
    end
  end

  describe '#create' do
    it 'sends the shop key, the idempotency key and the mapped fields, and returns the order' do
      stub = stub_request(:post, orders_url).to_return(status: 201, body: order_json.to_json)

      operation = client.create(request_params, idempotency_key: 'idem-1')

      expect(operation.id).to eq('or_1')
      expect(operation.state).to eq('open')
      expect(operation.amount_minor).to eq(2_400_000)
      expect(operation.url).to eq('https://pay.example.test/or_1')
      expect(stub).to have_been_requested.with(headers: { 'Authorization' => 'Bearer key_test', 'Idempotency-Key' => 'idem-1' }) { |req|
        body = JSON.parse(req.body)
        body.values_at('program', 'shippingAmount', 'discountAmount', 'merchantReference', 'returnUrl') ==
          ['bnpl', 50_000, 0, 'A-10482', 'https://shop.example.test/installment/result'] &&
          body['items'] == [{ 'title' => 'Куртка', 'category' => 'clothing', 'quantity' => 1, 'amount' => 2_350_000 }] &&
          !body.key?('expires_in')
      }
    end

    it 'sends the same idempotency key when the same request is repeated after a timeout' do
      stub = stub_request(:post, orders_url).to_return(status: 201, body: order_json.to_json)

      2.times { client.create(request_params, idempotency_key: 'idem-retry') }

      expect(stub).to have_been_requested.twice.with(headers: { 'Idempotency-Key' => 'idem-retry' })
    end

    it 'cuts a product title to 200 characters' do
      stub = stub_request(:post, orders_url).to_return(status: 201, body: order_json.to_json)
      request_params[:items].first[:title] = 'я' * 300

      client.create(request_params, idempotency_key: 'idem-2')

      expect(stub).to have_been_requested.with { |req| JSON.parse(req.body)['items'].first['title'].length == 200 }
    end

    it 'refuses when the merchant has no active connection' do
      connection.update!(revoked_at: Time.current)

      expect { client.create(request_params, idempotency_key: 'idem-3') }
        .to raise_error(ConnectMarket::Installments::Client::Refused)
    end

    it 'refuses a program that is not available (422) and a repeated key with other data (409)' do
      stub_request(:post, orders_url).to_return(status: 422, body: { error: { code: 'program_not_available' } }.to_json)
      expect { client.create(request_params, idempotency_key: 'a') }
        .to raise_error(ConnectMarket::Installments::Client::Refused, /422 program_not_available/)

      stub_request(:post, orders_url).to_return(status: 409, body: { error: { code: 'idempotency_conflict' } }.to_json)
      expect { client.create(request_params, idempotency_key: 'b') }
        .to raise_error(ConnectMarket::Installments::Client::Refused)
    end

    it 'treats 429, 5xx and retryable answers as unavailable' do
      stub_request(:post, orders_url).to_return(status: 429, body: '{}')
      expect { client.create(request_params, idempotency_key: 'c') }.to raise_error(ConnectMarket::Installments::Client::Unavailable)

      stub_request(:post, orders_url).to_return(status: 503, body: '')
      expect { client.create(request_params, idempotency_key: 'd') }.to raise_error(ConnectMarket::Installments::Client::Unavailable)

      stub_request(:post, orders_url).to_return(status: 400, body: { error: { code: 'busy', retryable: true } }.to_json)
      expect { client.create(request_params, idempotency_key: 'e') }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
    end

    it 'treats a timeout as unavailable' do
      stub_request(:post, orders_url).to_timeout

      expect { client.create(request_params, idempotency_key: 'f') }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
    end

    it 'does not follow a redirect and treats it as unavailable' do
      stub_request(:post, orders_url).to_return(status: 302, headers: { 'Location' => 'https://elsewhere.example.test/x' })

      expect { client.create(request_params, idempotency_key: 'g') }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
      expect(a_request(:get, 'https://elsewhere.example.test/x')).not_to have_been_made
    end

    it 'treats a success with a body that is not JSON as unavailable, since the order may exist' do
      stub_request(:post, orders_url).to_return(status: 201, body: 'not json')

      expect { client.create(request_params, idempotency_key: 'h') }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
    end

    it 'never puts the key in the error, even when the answer repeats it' do
      stub_request(:post, orders_url).to_return(status: 500, body: { error: { code: 'key_test leaked' } }.to_json)

      expect { client.create(request_params, idempotency_key: 'i') }.to raise_error(ConnectMarket::Installments::Client::Unavailable) { |error|
        expect(error.message).not_to include('key_test')
        expect(error.cause).to be_nil
      }
    end
  end

  describe 'the QR link and the waiting flag' do
    it 'reads a contract without the new fields as before' do
      stub_request(:post, orders_url).to_return(status: 201, body: order_json.to_json)

      operation = client.create(request_params, idempotency_key: 'qr-0')

      expect(operation.qr_url).to be_nil
      expect(operation.awaiting_customer).to be(false)
    end

    it 'reads a QR link and the waiting flag' do
      stub_request(:post, orders_url).to_return(status: 201,
                                                body: order_json.merge(qrUrl: 'https://qr.example.test/or_1', awaitingCustomer: true).to_json)

      operation = client.create(request_params, idempotency_key: 'qr-1')

      expect(operation.qr_url).to eq('https://qr.example.test/or_1')
      expect(operation.awaiting_customer).to be(true)
    end

    it 'drops a QR link that is not https text' do
      ['http://qr.example.test/or_1', 5, { 'url' => 'https://qr.example.test' }].each do |bad|
        stub_request(:post, orders_url).to_return(status: 201, body: order_json.merge(qrUrl: bad).to_json)

        expect(client.create(request_params, idempotency_key: "qr-bad-#{bad.hash}").qr_url).to be_nil
      end
    end

    it 'keeps the QR link and the page address out of the error text' do
      stub_request(:post, orders_url).to_return(status: 422, body: {
        error: { code: 'program_not_available', message: 'https://qr.example.test/or_1' },
        qrUrl: 'https://qr.example.test/or_1', pageUrl: 'https://pay.example.test/or_1'
      }.to_json)
      expect { client.create(request_params, idempotency_key: 'qr-err-1') }.to raise_error(ConnectMarket::Installments::Client::Refused) { |error|
        expect(error.message).not_to include('qr.example.test', 'qrUrl', 'pageUrl')
      }

      stub_request(:post, orders_url).to_return(status: 201, body: { qrUrl: 'https://qr.example.test/or_1' }.to_json)
      expect { client.create(request_params, idempotency_key: 'qr-err-2') }.to raise_error(ConnectMarket::Installments::Client::Unavailable) { |error|
        expect(error.message).not_to include('qr.example.test', 'qrUrl', 'pageUrl')
      }
    end
  end

  describe 'the down payment' do
    def create_with(extra)
      stub_request(:post, orders_url).to_return(status: 201, body: order_json.merge(extra).to_json)
      client.create(request_params, idempotency_key: "down-#{extra.hash}")
    end

    let(:full) do
      { status: 'signed', downPayment: { amount: 250_000, state: 'awaiting', expiresAt: '2027-01-10T10:00:00Z',
                                         customerMarkedAt: '2027-01-09T12:00:00Z', sellerUrl: 'https://seller.example.test/d/1' } }
    end

    it 'reads every field of the down payment' do
      down = create_with(full).down_payment

      expect(down.amount_minor).to eq(250_000)
      expect(down.state).to eq('awaiting')
      expect(down.expires_at).to eq(Time.iso8601('2027-01-10T10:00:00Z'))
      expect(down.claimed_at).to eq(Time.iso8601('2027-01-09T12:00:00Z'))
      expect(down.seller_url).to eq('https://seller.example.test/d/1')
    end

    it 'leaves the buyer mark empty when the gateway does not send it' do
      down = create_with(downPayment: { amount: 250_000, state: 'awaiting', expiresAt: '2027-01-10T10:00:00Z' }).down_payment

      expect(down.claimed_at).to be_nil
    end

    it 'reads no down payment when the field is absent' do
      expect(create_with({}).down_payment).to be_nil
    end

    it 'refuses a fractional down payment amount as unavailable' do
      expect { create_with(full.deep_merge(downPayment: { amount: 2500.5 })) }.to raise_error(described_class::Unavailable)
    end

    it 'keeps a not received state and reads an unknown state as awaiting' do
      expect(create_with(full.deep_merge(downPayment: { state: 'not_received' })).down_payment.state).to eq('not_received')
      expect(create_with(full.deep_merge(downPayment: { state: 'something_new' })).down_payment.state).to eq('awaiting')
    end

    it 'drops a seller link that is not https text' do
      expect(create_with(full.deep_merge(downPayment: { sellerUrl: 'http://seller.example.test/d/1' })).down_payment.seller_url).to be_nil
    end
  end

  describe 'a purchase number that is already in use' do
    let(:prior_json) { order_json.merge(orderId: 'or_prior', status: 'open') }
    let(:cancel_url) { "#{base}/v1/merchant/orders/or_prior/cancel" }
    let(:calls) { [] }
    let(:created) { { status: 201, body: order_json.merge(orderId: 'or_new').to_json } }

    def in_use_with(**attributes)
      { status: 409, body: { error: { code: 'reference_in_use' }, order: prior_json.merge(attributes) }.to_json }
    end

    # Answers the create calls in turn; the last answer repeats. Records each call in order.
    def stub_create(*answers)
      stub_request(:post, orders_url).to_return do |request|
        calls << [:create, request.headers['Idempotency-Key']]
        answers.length > 1 ? answers.shift : answers.first
      end
    end

    def stub_cancel(answer)
      stub_request(:post, cancel_url).to_return do |request|
        calls << [:cancel, request.headers['Idempotency-Key']]
        answer
      end
    end

    def create_count = calls.count { |kind, _| kind == :create }

    it 'cancels an open earlier contract, then creates again with a new key, in that order' do
      stub_create(in_use_with(status: 'open'), created)
      stub_cancel(status: 200, body: prior_json.merge(status: 'canceled').to_json)

      operation = client.create(request_params, idempotency_key: 'idem-r')

      expect(operation.id).to eq('or_new')
      expect(calls).to eq([[:create, 'idem-r'], [:cancel, 'or_prior-replaced'], [:create, 'idem-r-again']])
      expect(a_request(:post, cancel_url).with(headers: { 'Authorization' => 'Bearer key_test' })).to have_been_made.once
    end

    it 'cancels a signed earlier contract that still awaits the buyer' do
      stub_create(in_use_with(status: 'processing', awaitingCustomer: true), created)
      stub_cancel(status: 200, body: prior_json.merge(status: 'canceled').to_json)

      expect(client.create(request_params, idempotency_key: 'idem-r').id).to eq('or_new')
      expect(calls.map(&:first)).to eq(%i[create cancel create])
    end

    it 'refuses to cancel a signed earlier contract that does not await the buyer' do
      stub_create(in_use_with(status: 'processing', awaitingCustomer: false), created)

      expect { client.create(request_params, idempotency_key: 'idem-r') }
        .to raise_error(ConnectMarket::Installments::Client::Unavailable, 'previous installment order is still being processed')
      expect(calls).to eq([[:create, 'idem-r']])
    end

    it 'refuses a completed earlier contract and cancels nothing' do
      stub_create(in_use_with(status: 'completed'), created)

      expect { client.create(request_params, idempotency_key: 'idem-r') }
        .to raise_error(ConnectMarket::Installments::Client::Refused, 'installment purchase is already completed')
      expect(calls).to eq([[:create, 'idem-r']])
    end

    it 'does not cancel an earlier contract that is still canceling, and creates nothing' do
      stub_create(in_use_with(status: 'canceling'), created)

      expect { client.create(request_params, idempotency_key: 'idem-r') }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
      expect(calls).to eq([[:create, 'idem-r']])
    end

    it 'creates nothing when the cancel is not final: 202, 409, 503 or a lost answer' do
      [
        -> { stub_cancel(status: 202, body: prior_json.merge(status: 'canceling').to_json) },
        -> { stub_cancel(status: 409, body: { error: { code: 'not_cancelable' } }.to_json) },
        -> { stub_cancel(status: 503, body: '') },
        -> { stub_request(:post, cancel_url).to_timeout }
      ].each do |stub_cancel_outcome|
        calls.clear
        stub_create(in_use_with(status: 'open'), created)
        stub_cancel_outcome.call

        expect { client.create(request_params, idempotency_key: 'idem-r') }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
        expect(create_count).to eq(1)
      end
    end

    it 'waits for the next try when the cancel is 202 and the gateway no longer answers 409' do
      stub_create(in_use_with(status: 'processing', awaitingCustomer: true))
      stub_cancel(status: 202, body: prior_json.merge(status: 'canceling').to_json)
      expect { client.create(request_params, idempotency_key: 'idem-r') }.to raise_error(ConnectMarket::Installments::Client::Unavailable)

      calls.clear
      stub_create(created)

      expect(client.create(request_params, idempotency_key: 'idem-r').id).to eq('or_new')
      expect(calls).to eq([[:create, 'idem-r']])
    end

    it 'refuses a second in-use answer after the cancel, with exactly two creates and no loop' do
      stub_create(in_use_with(status: 'open'))
      stub_cancel(status: 200, body: prior_json.merge(status: 'canceled').to_json)

      expect { client.create(request_params, idempotency_key: 'idem-r') }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
      expect(create_count).to eq(2)
      expect(calls.count { |kind, _| kind == :cancel }).to eq(1)
    end

    it 'refuses another 409 as before, and cancels nothing' do
      stub_create({ status: 409, body: { error: { code: 'idempotency_conflict' } }.to_json }, created)

      expect { client.create(request_params, idempotency_key: 'idem-r') }.to raise_error(ConnectMarket::Installments::Client::Refused)
      expect(calls).to eq([[:create, 'idem-r']])
    end
  end

  describe '#fetch' do
    let!(:operation) do
      ConnectMarket::Installments::Operation.create!(seller: seller, operation_id: 'or_1', fingerprint: 'fp', state: 'open')
    end

    it 'maps the gateway statuses, and an unknown status is in review' do
      { 'processing' => 'signed', 'completed' => 'completed', 'canceling' => 'canceling',
        'canceled' => 'canceled', 'expired' => 'expired', 'weird_new_status' => 'review' }.each do |gateway, ours|
        stub_request(:get, "#{base}/v1/merchant/orders/or_1").to_return(
          status: 200, body: order_json.merge(status: gateway, cancelable: { allowed: true, reason: nil }).to_json
        )

        expect(client.fetch('or_1').state).to eq(ours)
      end
    end

    it 'reads the cancelable flag and reason' do
      stub_request(:get, "#{base}/v1/merchant/orders/or_1").to_return(
        status: 200, body: order_json.merge(status: 'completed', cancelable: { allowed: false, reason: 'already_fulfilled' }).to_json
      )

      operation = client.fetch('or_1')

      expect(operation.cancelable).to be(false)
      expect(operation.reason).to eq('already_fulfilled')
    end

    it 'uses the key of the connection that owns the operation' do
      stub = stub_request(:get, "#{base}/v1/merchant/orders/or_1").to_return(status: 200, body: order_json.to_json)

      client.fetch('or_1')

      expect(stub).to have_been_requested.with(headers: { 'Authorization' => 'Bearer key_test' })
    end

    it 'refuses an operation this system does not know' do
      expect { client.fetch('or_unknown') }.to raise_error(ConnectMarket::Installments::Client::Refused)
    end
  end

  describe '#cancel' do
    let!(:operation) do
      ConnectMarket::Installments::Operation.create!(seller: seller, operation_id: 'or_1', fingerprint: 'fp', state: 'open')
    end
    let(:cancel_url) { "#{base}/v1/merchant/orders/or_1/cancel" }

    it 'returns canceled on 200 with status canceled' do
      stub_request(:post, cancel_url).to_return(status: 200, body: order_json.merge(status: 'canceled').to_json)

      expect(client.cancel('or_1', idempotency_key: 'c-1')).to eq(:canceled)
    end

    it 'returns pending on 202, and on 200 that is still canceling' do
      stub_request(:post, cancel_url).to_return(status: 202, body: order_json.merge(status: 'canceling').to_json)
      expect(client.cancel('or_1', idempotency_key: 'c-2')).to eq(:pending)

      stub_request(:post, cancel_url).to_return(status: 200, body: order_json.merge(status: 'canceling').to_json)
      expect(client.cancel('or_1', idempotency_key: 'c-3')).to eq(:pending)
    end

    it 'returns canceled on 200 with status expired, since an expired contract is no contract' do
      stub_request(:post, cancel_url).to_return(status: 200, body: order_json.merge(status: 'expired').to_json)

      expect(client.cancel('or_1', idempotency_key: 'c-expired')).to eq(:canceled)
    end

    it 'returns pending on 200 with a status it does not know, and on a 200 body it cannot read' do
      stub_request(:post, cancel_url).to_return(status: 200, body: order_json.merge(status: 'unheard_of').to_json)
      expect(client.cancel('or_1', idempotency_key: 'c-unknown')).to eq(:pending)

      stub_request(:post, cancel_url).to_return(status: 200, body: 'not json at all')
      expect(client.cancel('or_1', idempotency_key: 'c-unreadable')).to eq(:pending)
    end

    it 'returns refused for already_fulfilled and not_cancelable' do
      %w[already_fulfilled not_cancelable].each do |code|
        stub_request(:post, cancel_url).to_return(status: 409, body: { error: { code: code } }.to_json)

        expect(client.cancel('or_1', idempotency_key: "c-#{code}")).to eq(:refused)
      end
    end

    it 'raises refused for another 409, and unavailable for 5xx' do
      stub_request(:post, cancel_url).to_return(status: 409, body: { error: { code: 'other' } }.to_json)
      expect { client.cancel('or_1', idempotency_key: 'c-4') }.to raise_error(ConnectMarket::Installments::Client::Refused)

      stub_request(:post, cancel_url).to_return(status: 500, body: '')
      expect { client.cancel('or_1', idempotency_key: 'c-5') }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
    end
  end

  describe 'the request id of a refusal' do
    let(:plain_message) { 'installments gateway refused (422 program_not_available)' }

    def refusal_message(error)
      stub_request(:post, orders_url).to_return(status: 422, body: {
        error: { code: 'program_not_available', retryable: false }.merge(error)
      }.to_json)
      client.create(request_params, idempotency_key: SecureRandom.uuid)
      nil
    rescue ConnectMarket::Installments::Client::Refused => refused
      refused.message
    end

    it 'names the request id after the code' do
      expect(refusal_message(requestId: 'req-example-0001'))
        .to eq('installments gateway refused (422 program_not_available, request req-example-0001)')
    end

    it 'says nothing about a request when the gateway sends no request id' do
      expect(refusal_message({})).to eq(plain_message)
    end

    it 'leaves out a request id that is not a plain identifier, and the gateway\'s own message' do
      ['req example', "req\nexample", 'r' * 200, 12_345].each do |bad_id|
        expect(refusal_message(requestId: bad_id)).to eq(plain_message)
      end
      expect(refusal_message(message: 'секретный текст шлюза', requestId: 'req-1'))
        .not_to include('секретный текст шлюза')
    end
  end

  describe '#fulfill' do
    let!(:operation) do
      ConnectMarket::Installments::Operation.create!(seller: seller, operation_id: 'or_1', fingerprint: 'fp', state: 'completed')
    end
    let(:fulfill_url) { "#{base}/v1/merchant/orders/or_1/fulfill" }

    it 'is accepted on 2xx and refused on 409 invalid_state' do
      stub_request(:post, fulfill_url).to_return(status: 200, body: '{}')
      expect(client.fulfill('or_1', idempotency_key: 'f-1')).to eq(:accepted)

      stub_request(:post, fulfill_url).to_return(status: 409, body: { error: { code: 'invalid_state' } }.to_json)
      expect(client.fulfill('or_1', idempotency_key: 'f-2')).to eq(:refused)
    end

    it 'raises unavailable on 503' do
      stub_request(:post, fulfill_url).to_return(status: 503, body: '')

      expect { client.fulfill('or_1', idempotency_key: 'f-3') }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
    end
  end

  describe '#return_goods' do
    let!(:operation) do
      ConnectMarket::Installments::Operation.create!(seller: seller, operation_id: 'or_1', fingerprint: 'fp', state: 'completed')
    end
    let(:return_url) { "#{base}/v1/merchant/orders/or_1/return" }

    it 'posts an empty body with the key and the contract key, and reads returned on 200 with status returned' do
      stub = stub_request(:post, return_url).with(
        headers: { 'Idempotency-Key' => 'r-1', 'Authorization' => 'Bearer key_test' }, body: '{}'
      ).to_return(status: 200, body: order_json.merge(status: 'returned').to_json)

      expect(client.return_goods('or_1', idempotency_key: 'r-1')).to eq(:returned)
      expect(stub).to have_been_requested.once
    end

    it 'reads any other 2xx as returning, including 202 and a 200 that is still returning' do
      stub_request(:post, return_url).to_return(status: 202, body: order_json.merge(status: 'returning').to_json)
      expect(client.return_goods('or_1', idempotency_key: 'r-2')).to eq(:returning)

      stub_request(:post, return_url).to_return(status: 200, body: order_json.merge(status: 'returning').to_json)
      expect(client.return_goods('or_1', idempotency_key: 'r-3')).to eq(:returning)
    end

    it 'maps the 409 and 422 answers to their outcome' do
      { [409, 'operation_busy'] => :busy, [409, 'payout_in_progress'] => :payout_in_progress,
        [409, 'invalid_state'] => :refused, [422, 'program_not_available'] => :refused, [422, 'not_available'] => :refused }
        .each do |(status, code), outcome|
        stub_request(:post, return_url).to_return(status: status, body: { error: { code: code } }.to_json)

        expect(client.return_goods('or_1', idempotency_key: "r-#{code}")).to eq(outcome)
      end
    end

    it 'reads operation_busy as busy even when the gateway marks it retryable' do
      stub_request(:post, return_url).to_return(status: 409, body: { error: { code: 'operation_busy', retryable: true } }.to_json)

      expect(client.return_goods('or_1', idempotency_key: 'r-busy')).to eq(:busy)
    end

    it 'raises unavailable on 500, and refused on another 4xx' do
      stub_request(:post, return_url).to_return(status: 500, body: '')
      expect { client.return_goods('or_1', idempotency_key: 'r-5') }.to raise_error(ConnectMarket::Installments::Client::Unavailable)

      stub_request(:post, return_url).to_return(status: 404, body: { error: { code: 'unknown' } }.to_json)
      expect { client.return_goods('or_1', idempotency_key: 'r-4') }.to raise_error(ConnectMarket::Installments::Client::Refused)
    end

    it 'reads returning and returned contracts from the order' do
      { 'returning' => 'returning', 'returned' => 'returned' }.each do |gateway, ours|
        stub_request(:get, "#{base}/v1/merchant/orders/or_1").to_return(
          status: 200, body: order_json.merge(status: gateway, cancelable: { allowed: false, reason: nil }).to_json
        )

        expect(client.fetch('or_1').state).to eq(ours)
      end
    end

    it 'refuses to create a purchase number whose contract was returned, and creates nothing' do
      stub_request(:post, orders_url).to_return(
        status: 409, body: { error: { code: 'reference_in_use' }, order: order_json.merge(orderId: 'or_prior', status: 'returned') }.to_json
      )

      expect { client.create(request_params, idempotency_key: 'idem-ret') }.to raise_error(ConnectMarket::Installments::Client::Refused)
      expect(a_request(:post, orders_url)).to have_been_made.once
    end
  end

  describe '#verify_event' do
    let(:timestamp) { Time.now.to_i }
    let(:body) do
      { eventId: 'ev_1', type: 'order.updated', version: 1, occurredAt: '2026-12-22T12:03:03Z',
        connectionId: 'cn_test', orderId: 'or_1' }.to_json
    end
    let(:good) { sign('whsec_test', timestamp, body) }

    def headers(signature: "v1=#{good}", at: timestamp)
      { 'Connect-Timestamp' => at.to_s, 'Connect-Signature' => signature }
    end

    it 'gives the same event for a webhook delivered twice, so the event id can drop the repeat' do
      first = client.verify_event(body, headers)
      second = client.verify_event(body, headers)

      expect(second).to eq(first)
      expect(second.id).to eq('ev_1')
    end

    it 'carries no status: the order is read again, so a late webhook cannot bring an old state' do
      event = client.verify_event(body, headers)

      expect(event.members).to eq(%i[id operation_id occurred_at])
    end

    it 'accepts a valid signature and returns the event' do
      event = client.verify_event(body, headers)

      expect(event.id).to eq('ev_1')
      expect(event.operation_id).to eq('or_1')
    end

    it 'accepts a header with two signatures when one is valid' do
      event = client.verify_event(body, headers(signature: "v1=#{'0' * 64}, v1=#{good}"))

      expect(event.id).to eq('ev_1')
    end

    it 'refuses a wrong signature, a changed body and a signature from another connection' do
      expect { client.verify_event(body, headers(signature: "v1=#{'0' * 64}")) }
        .to raise_error(ConnectMarket::Installments::Client::SignatureError)
      expect { client.verify_event(body.sub('or_1', 'or_2'), headers) }
        .to raise_error(ConnectMarket::Installments::Client::SignatureError)
      other = sign('whsec_other', timestamp, body)
      expect { client.verify_event(body, headers(signature: "v1=#{other}")) }
        .to raise_error(ConnectMarket::Installments::Client::SignatureError)
    end

    it 'refuses an old timestamp and a missing one' do
      old = timestamp - 301
      expect { client.verify_event(body, headers(signature: "v1=#{sign('whsec_test', old, body)}", at: old)) }
        .to raise_error(ConnectMarket::Installments::Client::SignatureError)
      expect { client.verify_event(body, { 'Connect-Signature' => "v1=#{good}" }) }
        .to raise_error(ConnectMarket::Installments::Client::SignatureError)
    end

    it 'refuses an unknown or revoked connection, and broken JSON' do
      unknown = body.sub('cn_test', 'cn_nobody')
      expect { client.verify_event(unknown, headers(signature: "v1=#{sign('whsec_test', timestamp, unknown)}")) }
        .to raise_error(ConnectMarket::Installments::Client::SignatureError)

      connection.update!(revoked_at: Time.current)
      expect { client.verify_event(body, headers) }.to raise_error(ConnectMarket::Installments::Client::SignatureError)

      broken = '{not json'
      expect { client.verify_event(broken, headers(signature: "v1=#{sign('whsec_test', timestamp, broken)}")) }
        .to raise_error(ConnectMarket::Installments::Client::SignatureError)
    end
  end

  describe 'platform calls' do
    it 'signs the code exchange with the platform credentials, not a shop key' do
      stub = stub_request(:post, "#{base}/v1/connect/token").to_return(
        status: 200, body: { connectionId: 'cn_1', merchantId: 'mer_1', mode: 'test', apiKey: 'k', webhookSecret: 'w' }.to_json
      )

      reply = client.exchange_code(requestId: 'rq_1', code: 'code', redirectUri: 'https://x', codeVerifier: 'v')

      expect(reply['connectionId']).to eq('cn_1')
      expect(stub).to have_been_requested.with(headers: { 'Authorization' => "Basic #{Base64.strict_encode64('platform-test:platform-secret-test')}" })
    end

    it 'revokes a connection by its id' do
      stub = stub_request(:post, "#{base}/v1/connect/connections/cn_test/revoke").to_return(status: 200, body: '{}')

      client.revoke_connection('cn_test')

      expect(stub).to have_been_requested
    end
  end

  describe '#calculator' do
    let(:calculator_url) { "#{base}/v1/merchant/calculator" }
    let(:calculator_request) { { merchant_id: 'mer_test', currency: 'RUB', price: 10_000_000, category: 'electronics' } }
    let(:valid_until) { '2027-01-22T10:00:00Z' }
    let(:selected) do
      { installments: 3, interval: 'month', downPayment: 0, regularPayment: 3_333_334, markup: 0, totalAmount: 10_000_000 }
    end

    it 'reads the options that have a selected plan and drops the others' do
      stub_request(:post, calculator_url).to_return(status: 200, body: { validUntil: valid_until, options: [
        { program: 'bnpl', title: 'Без наценки', selected: selected, extra: 'y' },
        { program: 'bnpl', title: 'Нет плана', unavailableReason: 'amount_too_low' },
        { program: 'loan', title: 'Другое', selected: selected }
      ] }.to_json)

      answer = client.calculator(calculator_request)

      expect(answer).to eq(valid_until: Time.iso8601(valid_until), options: [
        { program: 'bnpl', title: 'Без наценки', down_payment: 0, installments: 3, interval: 'month',
          regular_payment: 3_333_334, markup: 0, total_amount: 10_000_000 }
      ])
    end

    it 'drops only the option whose amount is fractional' do
      stub_request(:post, calculator_url).to_return(status: 200, body: { validUntil: valid_until, options: [
        { program: 'bnpl', title: 'Дробная', selected: selected.merge(regularPayment: 1.5) },
        { program: 'bnpl', title: 'Целая', selected: selected }
      ] }.to_json)

      expect(client.calculator(calculator_request)[:options].map { |option| option[:title] }).to eq(['Целая'])
    end

    it 'keeps an unknown interval as nil and drops an option with fewer than one instalment' do
      stub_request(:post, calculator_url).to_return(status: 200, body: { validUntil: valid_until, options: [
        { program: 'bnpl', title: 'Год', selected: selected.merge(interval: 'year') },
        { program: 'bnpl', title: 'Ноль', selected: selected.merge(installments: 0) }
      ] }.to_json)

      options = client.calculator(calculator_request)[:options]

      expect(options.map { |option| [option[:title], option[:interval]] }).to eq([['Год', nil]])
    end

    it 'answers Unavailable when options is not a list' do
      stub_request(:post, calculator_url).to_return(status: 200, body: { validUntil: valid_until, options: 'x' }.to_json)

      expect { client.calculator(calculator_request) }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
    end

    it 'answers Unavailable when the answer has no options' do
      stub_request(:post, calculator_url).to_return(status: 200, body: { validUntil: valid_until }.to_json)

      expect { client.calculator(calculator_request) }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
    end

    it 'answers Refused for a revoked key' do
      stub_request(:post, calculator_url).to_return(status: 401, body: { error: { code: 'unauthorized' } }.to_json)

      expect { client.calculator(calculator_request) }.to raise_error(ConnectMarket::Installments::Client::Refused)
    end
  end

  # The published examples are fixtures copied unchanged: they must pass as written.
  describe '#programs and #summary' do
    let(:programs_url) { "#{base}/v1/merchant/programs" }
    let(:order_url) { "#{base}/v1/merchant/orders/or_1" }
    let(:programs_request) do
      { merchant_id: 'mer_test', currency: 'RUB', shipping_minor: 50_000, discount_minor: 0,
        items: [{ title: 'Куртка', category: 'clothing', quantity: 1, amount_minor: 2_350_000 }] }
    end
    let(:schedule_rows) { [{ n: 1, dueDate: '2027-01-22', amount: 800_000 }] }
    let(:terms) { { planTitle: '3 месяца', downPayment: 0, markup: 0, totalAmount: 2_400_000, schedule: schedule_rows } }
    let(:operation) do
      ConnectMarket::Installments::Operation.create!(seller: seller, operation_id: 'or_1', fingerprint: 'fp', state: 'completed')
    end

    it 'keeps the kinds it knows, drops the others and every field it does not read' do
      stub_request(:post, programs_url).to_return(status: 200, body: { programs: [
        { program: 'bnpl', title: 'Без наценки', subtitle: 'x', example: terms, extra: 'y' },
        { program: 'loan', title: 'Другое', subtitle: 'z', example: terms },
        { program: 'murabaha', title: 'С наценкой', subtitle: 'w', example: terms.merge(markup: 1.5) }
      ] }.to_json)

      programs = client.programs(programs_request)

      expect(programs).to eq([{ program: 'bnpl', title: 'Без наценки', subtitle: 'x',
                                example: { plan_title: '3 месяца', down_payment: 0, markup: 0, total_amount: 2_400_000,
                                           schedule: [{ n: 1, due_date: '2027-01-22', amount: 800_000 }] } }])
    end

    it 'sends only the four fields the gateway reads' do
      stub = stub_request(:post, programs_url).with do |req|
        JSON.parse(req.body).keys.sort == %w[currency discountAmount items shippingAmount]
      end.to_return(status: 200, body: { programs: [] }.to_json)

      expect(client.programs(programs_request)).to eq([])
      expect(stub).to have_been_requested
    end

    it 'answers an empty list as an empty list' do
      stub_request(:post, programs_url).to_return(status: 200, body: { programs: [] }.to_json)

      expect(client.programs(programs_request)).to eq([])
    end

    it 'answers Unavailable when the gateway does not answer' do
      stub_request(:post, programs_url).to_timeout

      expect { client.programs(programs_request) }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
    end

    it 'answers Unavailable for a programs field that is not a list' do
      stub_request(:post, programs_url).to_return(status: 200, body: { programs: 'x' }.to_json)

      expect { client.programs(programs_request) }.to raise_error(ConnectMarket::Installments::Client::Unavailable)
    end

    it 'reads the summary of a completed contract' do
      operation
      stub_request(:get, order_url).to_return(status: 200, body: { orderId: 'or_1', status: 'completed', summary: {
        partnerTitle: 'Партнёр', program: 'murabaha', planTitle: '6 месяцев', downPayment: 0, markup: 288_000,
        regularPayment: 848_000, lastDueDate: '2027-06-22', totalAmount: 5_088_000, schedule: schedule_rows
      } }.to_json)

      expect(client.summary('or_1')).to include(partner_title: 'Партнёр', program: 'murabaha', markup: 288_000,
                                                total_amount: 5_088_000, last_due_date: '2027-06-22')
    end

    it 'answers nil when the gateway sends no summary' do
      operation
      stub_request(:get, order_url).to_return(status: 200, body: { orderId: 'or_1', status: 'completed' }.to_json)

      expect(client.summary('or_1')).to be_nil
    end

    it 'refuses a fractional amount in the summary, without showing the partner' do
      operation
      stub_request(:get, order_url).to_return(status: 200, body: { orderId: 'or_1', status: 'completed', summary: {
        partnerTitle: 'Партнёр', program: 'bnpl', planTitle: 'x', downPayment: 0, markup: 0.5, regularPayment: 1,
        lastDueDate: '2027-03-22', totalAmount: 1, schedule: []
      } }.to_json)

      expect { client.summary('or_1') }.to(raise_error(ConnectMarket::Installments::Client::Unavailable) do |error|
        expect(error.message).not_to include('Партнёр')
      end)
    end
  end

  describe 'against the published examples' do
    include ActiveSupport::Testing::TimeHelpers

    def example(name)
      JSON.parse(Rails.root.join('spec/fixtures/connect_installments', "#{name}.json").read)
    end

    def request_from(fixture)
      r = fixture['create']['request']
      { merchant_id: 'mer_test', currency: r['currency'], amount_minor: 4_800_000,
        shipping_minor: r['shippingAmount'], discount_minor: r['discountAmount'],
        order_reference: r['merchantReference'], return_url: r['returnUrl'], program: r['program'],
        items: r['items'].map { |i| { title: i['title'], category: i['category'], quantity: i['quantity'], amount_minor: i['amount'] } } }
    end

    def operation_row(id)
      ConnectMarket::Installments::Operation.find_or_create_by!(operation_id: id) { |row| row.seller = seller; row.fingerprint = "fp" }
    end

    %w[order-bnpl order-murabaha].each do |name|
      it "sends the #{name} create request unchanged and takes the amount from the order" do
        fixture = example(name)
        stub = stub_request(:post, orders_url).to_return(status: 201, body: fixture['create']['response']['body'].to_json)

        operation = client.create(request_from(fixture), idempotency_key: fixture['create']['headers']['Idempotency-Key'])

        expect(stub).to have_been_requested.with(headers: { 'Idempotency-Key' => fixture['create']['headers']['Idempotency-Key'] }) { |req|
          JSON.parse(req.body) == fixture['create']['request']
        }
        expect(operation.amount_minor).to eq(4_800_000)
        expect(operation.state).to eq('open')
      end
    end

    it 'maps every status of the published orders' do
      map = { 'open' => 'open', 'processing' => 'signed', 'completed' => 'completed',
              'canceling' => 'canceling', 'canceled' => 'canceled', 'expired' => 'expired' }
      %w[order-bnpl order-murabaha].each do |name|
        example(name)['get'].each_value do |answer|
          id = answer['body']['orderId']
          operation_row(id)
          stub_request(:get, "#{base}/v1/merchant/orders/#{id}").to_return(status: 200, body: answer['body'].to_json)

          expect(client.fetch(id).state).to eq(map.fetch(answer['body']['status']))
        end
      end
    end

    it 'answers cancel as the published examples do' do
      fixture = example('order-bnpl')
      operation_row('or_Example0001')
      cancel_url = "#{base}/v1/merchant/orders/or_Example0001/cancel"

      fixture['cancel'].each do |key, answer|
        stub_request(:post, cancel_url).to_return(status: answer['status'], body: answer['body'].to_json)
        expected = key == 'canceled' ? :canceled : :pending
        expect(client.cancel('or_Example0001', idempotency_key: "c-#{key}")).to eq(expected)
      end
    end

    it 'answers fulfill as the published example does' do
      fixture = example('order-bnpl')
      operation_row('or_Example0001')
      stub_request(:post, "#{base}/v1/merchant/orders/or_Example0001/fulfill")
        .to_return(status: fixture['fulfill']['status'], body: fixture['fulfill']['body'].to_json)

      expect(client.fulfill('or_Example0001', idempotency_key: 'f-1')).to eq(:accepted)
    end

    it 'classifies every published error: retryable is unavailable, the rest is refused' do
      example('errors').each do |answer|
        retryable = answer['body']['error']['retryable']
        stub_request(:post, orders_url).to_return(status: answer['status'], body: answer['body'].to_json)

        expect { client.create(request_from(example('order-bnpl')), idempotency_key: 'e') }
          .to raise_error(retryable ? ConnectMarket::Installments::Client::Unavailable : ConnectMarket::Installments::Client::Refused)
      end
    end

    it 'answers the cancel and fulfill conflicts of the published errors as refused' do
      operation_row('or_Example0001')
      example('errors').each do |answer|
        code = answer['body']['error']['code']
        if %w[already_fulfilled not_cancelable].include?(code)
          stub_request(:post, "#{base}/v1/merchant/orders/or_Example0001/cancel").to_return(status: answer['status'], body: answer['body'].to_json)
          expect(client.cancel('or_Example0001', idempotency_key: 'x')).to eq(:refused)
        elsif code == 'invalid_state'
          stub_request(:post, "#{base}/v1/merchant/orders/or_Example0001/fulfill").to_return(status: answer['status'], body: answer['body'].to_json)
          expect(client.fulfill('or_Example0001', idempotency_key: 'x')).to eq(:refused)
        end
      end
    end

    describe 'the published webhook' do
      let(:webhook) { example('webhook') }

      before do
        ConnectMarket::Installments::Connection.create!(
          seller: seller, connection_id: 'cn_Example0001', merchant_id: 'mer_example', mode: 'test',
          api_key: 'key_test', webhook_secret: webhook['secret']
        )
      end

      it 'accepts the valid signature at the time it was sent' do
        travel_to Time.at(1_797_940_983) do
          event = client.verify_event(webhook['rawBody'], webhook['headers'])

          expect(event.id).to eq('ev_Example0001')
          expect(event.operation_id).to eq('or_Example0001')
        end
      end

      it 'accepts either of two signatures during a secret rotation' do
        travel_to Time.at(1_797_940_983) do
          expect(client.verify_event(webhook['rawBody'], webhook['headersDuringSecretRotation']).id).to eq('ev_Example0001')
        end
      end

      it 'refuses the same valid request when it is read later, as an old one' do
        expect { client.verify_event(webhook['rawBody'], webhook['headers']) }
          .to raise_error(ConnectMarket::Installments::Client::SignatureError)
      end

      it 'refuses each request the examples must reject' do
        travel_to Time.at(1_797_940_983) do
          webhook['mustBeRejected'].each do |bad|
            expect { client.verify_event(bad['rawBody'], bad.slice('Connect-Timestamp', 'Connect-Signature')) }
              .to raise_error(ConnectMarket::Installments::Client::SignatureError), bad['why']
          end
        end
      end
    end
  end
end
