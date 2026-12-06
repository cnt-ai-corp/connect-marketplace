# A fake Connect ID: discovery, signing keys and a token endpoint that answers
# with an ID token carrying the claims a spec asks for.
module ConnectIdStub
  ISSUER = ENV.fetch('CONNECT_ID_ISSUER')
  KEY = OpenSSL::PKey::RSA.generate(2048)
  JWK = JWT::JWK.new(KEY, kid: 'connect-id-test')

  def stub_connect_id(claims:, token_status: 200)
    stub_request(:get, "#{ISSUER}/.well-known/openid-configuration").to_return(
      status: 200,
      headers: { 'Content-Type' => 'application/json' },
      body: {
        issuer: ISSUER,
        authorization_endpoint: "#{ISSUER}/oauth/v2/authorize",
        token_endpoint: "#{ISSUER}/oauth/v2/token",
        jwks_uri: "#{ISSUER}/oauth/v2/keys",
        id_token_signing_alg_values_supported: ['RS256']
      }.to_json
    )
    stub_request(:get, "#{ISSUER}/oauth/v2/keys").to_return(
      status: 200, headers: { 'Content-Type' => 'application/json' }, body: { keys: [JWK.export] }.to_json
    )
    stub_request(:post, "#{ISSUER}/oauth/v2/token").to_return(
      status: token_status,
      headers: { 'Content-Type' => 'application/json' },
      body: { access_token: 'at', token_type: 'Bearer', id_token: id_token(claims) }.to_json
    )
  end

  def id_token(claims)
    payload = {
      iss: ISSUER,
      aud: ENV.fetch('CONNECT_ID_CLIENT_ID'),
      iat: Time.now.to_i,
      exp: 10.minutes.from_now.to_i
    }.merge(claims)

    JWT.encode(payload, KEY, 'RS256', kid: JWK.kid)
  end
end

RSpec.configure { |config| config.include ConnectIdStub }
