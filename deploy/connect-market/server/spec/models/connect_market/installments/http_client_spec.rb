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
    { merchant_id: 'mer_test', currency: 'RUB', amount_minor: 2400000, shipping_minor: 50_000, discount_minor: 0,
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

  # The published examples are fixtures copied unchanged: they must pass as written.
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
