require 'rails_helper'

# Fake encryption keys for specs only. The models encrypt the keys once they load.
ActiveRecord::Encryption.configure(primary_key: 'spec-only-not-a-secret', key_derivation_salt: 'spec-only-salt')

RSpec.describe ConnectMarket::Installments::ConnectShop do
  let(:base) { 'https://installments.test' }
  let(:platform) do
    ConnectMarket::Installments::HttpClient.new(api_url: base, platform_id: 'platform-test', platform_secret: 'platform-secret-test')
  end
  let(:store) { create(:store, default: true) }
  let(:seller) { create(:seller, :approved, store: store, name: 'Shop') }
  let(:user) { create(:admin_user, :without_admin_role).tap { |member| seller.add_user(member) } }
  let(:env) { { 'SPREE_HOST' => 'connect.example.test', 'CONNECT_STOREFRONT_URL' => 'https://store.example.test' } }
  let(:requests_url) { "#{base}/v1/connect/requests" }
  let(:token_url) { "#{base}/v1/connect/token" }
  let(:gateway) do
    ConnectMarket::Installments::Gateway.create!(store: store, name: 'Рассрочка', active: true,
                                                 storefront_visible: true, capture_method: 'manual')
  end

  around do |example|
    with_env(env) { example.run }
  end

  before do
    allow(ConnectMarket::Installments::Connection).to receive(:encryption_ready?).and_return(true)
    stub_const('ConnectMarket::Installments::Gateway', Class.new(Spree::PaymentMethod))
    gateway
    stub_request(:post, requests_url).to_return(status: 200, body: {
      requestId: 'rq_1', authorizeUrl: 'https://connect.example.test/authorize/rq_1', expiresAt: '2027-01-01T10:15:00Z'
    }.to_json)
  end

  def with_env(values)
    previous = values.keys.to_h { |key| [key, ENV.fetch(key, nil)] }
    values.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    yield
  ensure
    previous.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  def token_answer(connection_id: 'cn_1', merchant_id: 'mer_1')
    { connectionId: connection_id, merchantId: merchant_id, mode: 'test', apiKey: 'key_1', webhookSecret: 'whsec_1' }
  end

  def make_connection(connection_id: 'cn_1', merchant_id: 'mer_1', **attributes)
    ConnectMarket::Installments::Connection.create!(
      seller: seller, connection_id: connection_id, merchant_id: merchant_id, mode: 'test',
      api_key: 'key_1', webhook_secret: 'whsec_1', **attributes
    )
  end

  describe '.start' do
    it 'asks for a request, stores only a digest of the state, and returns an https address' do
      stub = stub_request(:post, requests_url).to_return(status: 200, body: {
        requestId: 'rq_1', authorizeUrl: 'https://connect.example.test/authorize/rq_1', expiresAt: '2027-01-01T10:15:00Z'
      }.to_json)

      started = described_class.start(seller: seller, user: user, platform: platform)
      request = ConnectMarket::Installments::ConnectionRequest.last

      expect(started.authorize_url).to eq('https://connect.example.test/authorize/rq_1')
      expect(request.state_digest).to eq(ConnectMarket::Installments::ConnectionRequest.digest(started.state))
      expect(request.state_digest).not_to include(started.state)
      expect(request.request_id).to eq('rq_1')
      expect(stub).to have_been_requested.with { |req|
        body = JSON.parse(req.body)
        challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(request.code_verifier), padding: false)
        body.values_at('state', 'codeChallenge', 'codeChallengeMethod', 'redirectUri') ==
          [started.state, challenge, 'S256', 'https://connect.example.test/api/v3/seller/connect/installments/callback'] &&
          body['webhookUrl'] == "https://connect.example.test/api/v3/webhooks/payments/#{gateway.prefixed_id}" &&
          body['returnUrls'] == ['https://store.example.test/api/installments/return']
      }
    end

    it 'adds the seller site result address to the return addresses' do
      ConnectMarket::SellerSites::Provision.call(seller: seller, domain: 'movlaev.example.test', code: 'movlaev')
      stub = stub_request(:post, requests_url).to_return(status: 200, body: {
        requestId: 'rq_1', authorizeUrl: 'https://connect.example.test/authorize/rq_1', expiresAt: '2027-01-01T10:15:00Z'
      }.to_json)

      described_class.start(seller: seller, user: user, platform: platform)

      expect(stub).to have_been_requested.with { |req|
        JSON.parse(req.body)['returnUrls'] == ['https://store.example.test/api/installments/return',
                                               'https://movlaev.example.test/installment/result']
      }
    end

    it 'adds the temporary and the main site result addresses to the return addresses' do
      site = ConnectMarket::SellerSites::Provision.call(seller: seller, domain: 'movlaev.example.test', code: 'movlaev')
      site.update!(temporary_domain: 'movlaev.tmp.example.test')
      stub = stub_request(:post, requests_url).to_return(status: 200, body: {
        requestId: 'rq_1', authorizeUrl: 'https://connect.example.test/authorize/rq_1', expiresAt: '2027-01-01T10:15:00Z'
      }.to_json)

      described_class.start(seller: seller, user: user, platform: platform)

      expect(stub).to have_been_requested.with { |req|
        JSON.parse(req.body)['returnUrls'] == ['https://store.example.test/api/installments/return',
                                               'https://movlaev.tmp.example.test/installment/result',
                                               'https://movlaev.example.test/installment/result']
      }
    end

    it 'is not configured without a platform, a gateway, an encryption key or the public address' do
      expect { described_class.start(seller: seller, user: user, platform: nil) }
        .to raise_error(described_class::NotConfigured)

      Spree::PaymentMethod.where(type: 'ConnectMarket::Installments::Gateway').delete_all
      expect { described_class.start(seller: seller, user: user, platform: platform) }
        .to raise_error(described_class::NotConfigured)

      allow(ConnectMarket::Installments::Connection).to receive(:encryption_ready?).and_return(false)
      expect { described_class.start(seller: seller, user: user, platform: platform) }
        .to raise_error(described_class::NotConfigured)

      with_env('SPREE_HOST' => nil) do
        expect { described_class.start(seller: seller, user: user, platform: platform) }
          .to raise_error(described_class::NotConfigured)
      end
    end

    it 'refuses an authorize address that is not https' do
      stub_request(:post, requests_url).to_return(status: 200, body: {
        requestId: 'rq_1', authorizeUrl: 'http://connect.example.test/authorize', expiresAt: '2027-01-01T10:15:00Z'
      }.to_json)

      expect { described_class.start(seller: seller, user: user, platform: platform) }
        .to raise_error(ConnectMarket::Installments::Client::Unavailable)
    end
  end

  describe '.finish' do
    let!(:started) { described_class.start(seller: seller, user: user, platform: platform) }
    let(:request) { ConnectMarket::Installments::ConnectionRequest.last }

    def finish(state: started.state, request_id: 'rq_1', code: 'code_1')
      described_class.finish(state: state, code: code, request_id: request_id, platform: platform)
    end

    it 'connects the shop, makes the connection current and keeps the account off' do
      stub = stub_request(:post, token_url).to_return(status: 200, body: token_answer.to_json)

      expect(finish).to eq(:connected)

      account = ConnectMarket::Installments::Account.find_by(seller: seller)
      expect(account).to have_attributes(merchant_id: 'mer_1', status: 'approved', enabled: false)
      expect(account.current_connection.connection_id).to eq('cn_1')
      expect(account.current_connection.api_key).to eq('key_1')
      expect(stub).to have_been_requested.with { |req|
        JSON.parse(req.body).values_at('requestId', 'code', 'codeVerifier') == ['rq_1', 'code_1', request.code_verifier] &&
          JSON.parse(req.body)['redirectUri'] == 'https://connect.example.test/api/v3/seller/connect/installments/callback'
      }
    end

    it 'does not exchange the same state twice' do
      stub_request(:post, token_url).to_return(status: 200, body: token_answer.to_json)
      expect(finish).to eq(:connected)

      expect(finish).to eq(:failed)
      expect(a_request(:post, token_url)).to have_been_made.once
    end

    it 'refuses a foreign state, a wrong request id, a missing code and an expired request' do
      stub_request(:post, token_url).to_return(status: 200, body: token_answer.to_json)

      expect(finish(state: 'someone-else')).to eq(:failed)
      expect(finish(request_id: 'rq_other')).to eq(:failed)
      expect(finish(code: '')).to eq(:failed)

      request.update!(expires_at: 1.minute.ago)
      expect(finish).to eq(:failed)
      expect(a_request(:post, token_url)).not_to have_been_made
    end

    it 'refuses when the person has lost the right to change the seller profile' do
      seller.remove_user(user)
      stub_request(:post, token_url).to_return(status: 200, body: token_answer.to_json)

      expect(finish).to eq(:failed)
      expect(a_request(:post, token_url)).not_to have_been_made
    end

    it 'refuses a merchant already connected to another seller, and revokes the new connection' do
      other = create(:seller, :approved, store: store, name: 'Other')
      ConnectMarket::Installments::Account.create!(seller: other, merchant_id: 'mer_1', status: 'approved', enabled: true)
      stub_request(:post, token_url).to_return(status: 200, body: token_answer.to_json)
      revoke = stub_request(:post, "#{base}/v1/connect/connections/cn_1/revoke").to_return(status: 200, body: '{}')

      expect(finish).to eq(:failed)
      expect(revoke).to have_been_requested
      expect(ConnectMarket::Installments::Account.find_by(seller: seller)).to be_nil
    end

    it 'fails when the code exchange fails, and the request cannot be used again' do
      stub_request(:post, token_url).to_return(status: 500, body: '')

      expect(finish).to eq(:failed)
      expect(request.reload.used_at).to be_present
    end
  end

  describe '.disconnect' do
    it 'does nothing harmful without an account' do
      expect(described_class.disconnect(seller: seller, platform: platform)).to eq(:disconnected)
    end

    it 'revokes the connection, erases its keys and turns installments off' do
      connection = make_connection
      ConnectMarket::Installments::Account.create!(seller: seller, merchant_id: 'mer_1', status: 'approved',
                                                   enabled: true, current_connection: connection)
      revoke = stub_request(:post, "#{base}/v1/connect/connections/cn_1/revoke").to_return(status: 200, body: '{}')

      expect(described_class.disconnect(seller: seller, platform: platform)).to eq(:disconnected)

      expect(revoke).to have_been_requested
      expect(connection.reload).to have_attributes(api_key: nil, webhook_secret: nil)
      expect(connection.revoked_at).to be_present
      expect(ConnectMarket::Installments::Account.find_by(seller: seller)).to have_attributes(
        status: 'none', enabled: false, current_connection: nil
      )
    end

    it 'refuses while a purchase is open, or paid but not yet handed over, and keeps the keys' do
      connection = make_connection
      account = ConnectMarket::Installments::Account.create!(seller: seller, merchant_id: 'mer_1', status: 'approved',
                                                             enabled: true, current_connection: connection)
      operation = ConnectMarket::Installments::Operation.create!(seller: seller, operation_id: 'or_1', fingerprint: 'fp', state: 'signed')
      expect(operation.installment_connection).to eq(connection)
      revoke = stub_request(:post, "#{base}/v1/connect/connections/cn_1/revoke").to_return(status: 200, body: '{}')

      expect(described_class.disconnect(seller: seller, platform: platform)).to eq(:unfinished)
      operation.update!(state: 'completed')
      expect(described_class.disconnect(seller: seller, platform: platform)).to eq(:unfinished)

      expect(revoke).not_to have_been_requested
      expect(connection.reload.api_key).to eq('key_1')
      expect(account.reload).to have_attributes(enabled: false, current_connection: connection)
    end

    it 'allows a completed and handed-over purchase' do
      connection = make_connection
      ConnectMarket::Installments::Account.create!(seller: seller, merchant_id: 'mer_1', status: 'approved',
                                                   enabled: true, current_connection: connection)
      ConnectMarket::Installments::Operation.create!(seller: seller, operation_id: 'or_1', fingerprint: 'fp', state: 'completed',
                                                     handed_over_at: 1.hour.ago, handover_confirmed_at: 1.hour.ago)
      stub_request(:post, "#{base}/v1/connect/connections/cn_1/revoke").to_return(status: 200, body: '{}')

      expect(described_class.disconnect(seller: seller, platform: platform)).to eq(:disconnected)
    end

    it 'refuses while a purchase is being returned, and keeps the keys' do
      connection = make_connection
      ConnectMarket::Installments::Account.create!(seller: seller, merchant_id: 'mer_1', status: 'approved',
                                                   enabled: true, current_connection: connection)
      ConnectMarket::Installments::Operation.create!(seller: seller, operation_id: 'or_1', fingerprint: 'fp', state: 'returning',
                                                     handed_over_at: 1.hour.ago, handover_confirmed_at: 1.hour.ago)

      expect(described_class.disconnect(seller: seller, platform: platform)).to eq(:unfinished)
      expect(connection.reload.api_key).to eq('key_1')
    end

    it 'does not hold up a disconnect for a returned purchase' do
      connection = make_connection
      ConnectMarket::Installments::Account.create!(seller: seller, merchant_id: 'mer_1', status: 'approved',
                                                   enabled: true, current_connection: connection)
      ConnectMarket::Installments::Operation.create!(seller: seller, operation_id: 'or_1', fingerprint: 'fp', state: 'returned',
                                                     handed_over_at: 1.hour.ago, handover_confirmed_at: 1.hour.ago)
      stub_request(:post, "#{base}/v1/connect/connections/cn_1/revoke").to_return(status: 200, body: '{}')

      expect(described_class.disconnect(seller: seller, platform: platform)).to eq(:disconnected)
    end

    it 'keeps the keys when the gateway does not confirm the revoke' do
      connection = make_connection
      ConnectMarket::Installments::Account.create!(seller: seller, merchant_id: 'mer_1', status: 'approved',
                                                   enabled: true, current_connection: connection)
      stub_request(:post, "#{base}/v1/connect/connections/cn_1/revoke").to_return(status: 500, body: '')

      expect { described_class.disconnect(seller: seller, platform: platform) }
        .to raise_error(ConnectMarket::Installments::Client::Unavailable)
      expect(connection.reload.api_key).to eq('key_1')
      expect(ConnectMarket::Installments::Account.find_by(seller: seller).current_connection).to eq(connection)
    end
  end

  describe 'a test shop in the live audience' do
    let(:purchase) { Struct.new(:currency, :total, :line_items).new('RUB', BigDecimal('100'), []) }

    around do |example|
      previous_mode = ConnectMarket::Installments::Audience.mode
      previous_adapter = ConnectMarket::Installments::Client.adapter
      ConnectMarket::Installments::Audience.mode = 'live'
      ConnectMarket::Installments::Client.adapter = FakeInstallmentsClient.new
      example.run
    ensure
      ConnectMarket::Installments::Client.adapter = previous_adapter
      ConnectMarket::Installments::Audience.mode = previous_mode
    end

    before { allow(ConnectMarket::SingleSeller).to receive(:for).and_return(seller) }

    def connect_with(mode)
      connection = ConnectMarket::Installments::Connection.create!(
        seller: seller, connection_id: "cn_#{mode}", merchant_id: 'mer_1', mode: mode, api_key: 'key_1', webhook_secret: 'whsec_1'
      )
      ConnectMarket::Installments::Account.create!(seller: seller, merchant_id: 'mer_1', status: 'approved',
                                                   enabled: true, current_connection: connection)
    end

    it 'is closed to ordinary buyers' do
      connect_with('test')

      expect(ConnectMarket::Installments::Availability.call(purchase).reason).to eq(:closed)
    end

    it 'is open when the connection is live' do
      connect_with('live')

      expect(ConnectMarket::Installments::Availability.call(purchase).reason).to be_nil
    end
  end

  describe 'an order keeps the connection that created it' do
    it 'takes the current connection of the seller when it is created' do
      connection = make_connection
      ConnectMarket::Installments::Account.create!(seller: seller, merchant_id: 'mer_1', status: 'approved',
                                                   enabled: true, current_connection: connection)

      operation = ConnectMarket::Installments::Operation.create!(seller: seller, operation_id: 'or_9', fingerprint: 'fp')

      expect(operation.installment_connection).to eq(connection)
    end
  end

  # The published connection examples are fixtures copied unchanged.
  describe 'against the published connection examples' do
    let(:published) { JSON.parse(Rails.root.join('spec/fixtures/connect_installments/connect.json').read) }
    let(:published_platform) do
      ConnectMarket::Installments::HttpClient.new(
        api_url: base, platform_id: published.dig('platform', 'platformId'), platform_secret: published.dig('platform', 'secret')
      )
    end

    it 'signs every platform call with the example Basic header' do
      stub_request(:post, requests_url).to_return(status: 201, body: published['createRequest']['response']['body'].to_json)

      described_class.start(seller: seller, user: user, platform: published_platform)

      expect(a_request(:post, requests_url).with(headers: { 'Authorization' => published['createRequest']['headers']['Authorization'] }))
        .to have_been_made.once
    end

    it 'sends the same request fields as the example, and a challenge that matches its verifier' do
      ConnectMarket::SellerSites::Provision.call(seller: seller, domain: 'shop.example', code: 'shop')
      sent = {}
      stub_request(:post, requests_url).to_return do |req|
        sent[:body] = JSON.parse(req.body)
        { status: 201, headers: { 'Content-Type' => 'application/json' }, body: published['createRequest']['response']['body'].to_json }
      end

      described_class.start(seller: seller, user: user, platform: published_platform)
      request = ConnectMarket::Installments::ConnectionRequest.last
      body = sent.fetch(:body)

      expect(body.keys.sort).to eq(published['createRequest']['request'].keys.sort)
      expect(body['codeChallengeMethod']).to eq('S256')
      expect(body['returnUrls']).to include('https://shop.example/installment/result')
      expect(body['codeChallenge']).to eq(Base64.urlsafe_encode64(Digest::SHA256.digest(request.code_verifier), padding: false))
    end

    it 'derives the example challenge from the example verifier the same way' do
      verifier = published['token']['request']['codeVerifier']

      expect(Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false))
        .to eq(published['createRequest']['request']['codeChallenge'])
    end

    it 'exchanges the example code with the example verifier and connects the shop' do
      ConnectMarket::Installments::ConnectionRequest.create!(
        seller: seller, user: user,
        state_digest: ConnectMarket::Installments::ConnectionRequest.digest('example-state-0123456789'),
        code_verifier: published['token']['request']['codeVerifier'], request_id: 'cr_Example0001', expires_at: 10.minutes.from_now
      )
      stub = stub_request(:post, "#{base}/v1/connect/token").to_return(status: 200, body: published['token']['response']['body'].to_json)

      result = described_class.finish(state: 'example-state-0123456789', code: 'ExampleAuthorizationCode0001',
                                      request_id: 'cr_Example0001', platform: published_platform)

      expect(result).to eq(:connected)
      expect(ConnectMarket::Installments::Account.find_by(seller: seller).merchant_id).to eq('mr_Example0001')
      expect(stub).to have_been_requested.with(headers: { 'Authorization' => published['token']['headers']['Authorization'] }) { |req|
        body = JSON.parse(req.body)
        body.keys.sort == published['token']['request'].keys.sort &&
          body.slice('requestId', 'code', 'codeVerifier') == published['token']['request'].slice('requestId', 'code', 'codeVerifier')
      }
    end

    it 'answers a repeated revoke the same way as the example' do
      stub = stub_request(:post, "#{base}/v1/connect/connections/cn_Example0001/revoke")
             .to_return(status: 200, body: published['revoke']['response']['body'].to_json)

      2.times do
        expect(published_platform.revoke_connection('cn_Example0001')).to eq(published['revoke']['response']['body'])
      end
      expect(stub).to have_been_requested.twice.with(headers: { 'Authorization' => published['revoke']['headers']['Authorization'] })
    end

    it 'refuses the example platform and code errors, and never echoes a key or secret' do
      leak = published['token']['response']['body']
      published['errors'].select { |answer| %w[unauthorized invalid_grant redirect_uri_not_allowed].include?(answer['body']['error']['code']) }
                         .each do |answer|
        stub_request(:post, "#{base}/v1/connect/token")
          .to_return(status: answer['status'], body: answer['body'].merge('echo' => leak).to_json)

        expect {
          published_platform.exchange_code(requestId: 'cr_Example0001', code: 'x', redirectUri: 'https://x', codeVerifier: 'y')
        }.to raise_error(ConnectMarket::Installments::Client::Refused) { |error|
          expect(error.message).not_to include(published['platform']['secret'], leak['apiKey'], leak['webhookSecret'])
          expect(error.cause).to be_nil
        }
      end
    end
  end
end
