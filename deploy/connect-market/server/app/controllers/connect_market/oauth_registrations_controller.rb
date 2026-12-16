module ConnectMarket
  # RFC 7591 dynamic client registration, `POST /oauth/register`, for the apps
  # that connect a person to the buyer MCP by its address alone (ConnectWorker).
  #
  # Open registration would let anyone mint clients with any callback, so this
  # is a narrow door: a public client (no secret), the `shop` scope only, and a
  # callback that is either ConnectWorker's exact address or a loopback address
  # on the person's own machine. Everything else is refused.
  class OauthRegistrationsController < ActionController::API
    CONNECTWORKER_CALLBACK = 'https://my.worker.cnt.me/api/plugins/oauth/callback'.freeze
    CONNECTWORKER_NAME = 'ConnectWorker'.freeze
    LOOPBACK_HOSTS = %w[localhost 127.0.0.1 [::1]].freeze
    GRANT_TYPES = %w[authorization_code refresh_token].freeze
    MAX_REDIRECT_URIS = 5
    MAX_NAME_LENGTH = 60

    class Refused < StandardError
      attr_reader :error

      def initialize(error, description)
        @error = error
        super(description)
      end
    end

    rate_limit to: 30, within: 1.hour, only: :create, with: -> { refuse(:too_many_requests, 'rate_limited', 'Too many registrations. Try again later.') }

    def create
      metadata = parse_metadata
      redirect_uris = validate_redirect_uris(metadata['redirect_uris'])
      validate_client_type(metadata)

      application = find_or_register(redirect_uris, display_name(metadata, redirect_uris))
      render json: registration_body(application, redirect_uris), status: :created
    rescue Refused => e
      refuse(:bad_request, e.error, e.message)
    end

    private

    def parse_metadata
      parsed = JSON.parse(request.body.read)
      raise Refused.new('invalid_client_metadata', 'The body must be a JSON object.') unless parsed.is_a?(Hash)

      parsed
    rescue JSON::ParserError
      raise Refused.new('invalid_client_metadata', 'The body must be JSON.')
    end

    def validate_redirect_uris(value)
      uris = Array(value).map(&:to_s)
      if uris.empty? || uris.size > MAX_REDIRECT_URIS
        raise Refused.new('invalid_redirect_uri', "Send between 1 and #{MAX_REDIRECT_URIS} redirect_uris.")
      end

      uris.each do |uri|
        next if allowed_redirect_uri?(uri)

        raise Refused.new('invalid_redirect_uri', 'This redirect address is not allowed for sign-in to Connect Market.')
      end
      uris.uniq
    end

    def allowed_redirect_uri?(value)
      return true if value == CONNECTWORKER_CALLBACK

      uri = URI.parse(value)
      uri.scheme == 'http' && LOOPBACK_HOSTS.include?(uri.host) && uri.userinfo.nil? && uri.fragment.nil?
    rescue URI::InvalidURIError
      false
    end

    # Public clients only: a registration may not ask for a secret, for another
    # flow, or for a response type other than a code.
    def validate_client_type(metadata)
      method = metadata.fetch('token_endpoint_auth_method', 'none')
      raise Refused.new('invalid_client_metadata', 'Only token_endpoint_auth_method "none" is supported.') unless method == 'none'

      grants = Array(metadata.fetch('grant_types', GRANT_TYPES)).map(&:to_s)
      unless grants.present? && (grants - GRANT_TYPES).empty?
        raise Refused.new('invalid_client_metadata', 'Only authorization_code and refresh_token grants are supported.')
      end

      responses = Array(metadata.fetch('response_types', ['code'])).map(&:to_s)
      raise Refused.new('invalid_client_metadata', 'Only the "code" response type is supported.') unless responses == ['code']
    end

    # The name on the consent page comes from the callback, never from the
    # registrant's own words alone, so an app cannot pass itself off as another.
    def display_name(metadata, redirect_uris)
      return CONNECTWORKER_NAME if redirect_uris.all?(CONNECTWORKER_CALLBACK)

      given = metadata['client_name'].to_s.gsub(/[[:cntrl:]]/, '').strip.first(MAX_NAME_LENGTH).presence || 'AI app'
      "#{given} (on this computer)"
    end

    # ConnectWorker has one fixed callback and no secret, so everyone shares one
    # client. A loopback app gets its own, because its port is its own.
    def find_or_register(redirect_uris, name)
      store = Spree::Store.default
      scopes = BuyerOauth::SCOPE
      shared = redirect_uris == [CONNECTWORKER_CALLBACK]

      if shared
        existing = store.oauth_applications.find_by(name: name, redirect_uri: CONNECTWORKER_CALLBACK, scopes: scopes)
        return existing if existing
      end

      store.oauth_applications.create!(name: name, redirect_uri: redirect_uris.join("\n"), confidential: false, scopes: scopes)
    end

    def registration_body(application, redirect_uris)
      {
        client_id: application.uid,
        client_id_issued_at: application.created_at.to_i,
        client_name: application.name,
        redirect_uris: redirect_uris,
        grant_types: GRANT_TYPES,
        response_types: ['code'],
        token_endpoint_auth_method: 'none',
        scope: BuyerOauth::SCOPE
      }
    end

    def refuse(status, error, description)
      response.headers['Cache-Control'] = 'no-store'
      render json: { error: error, error_description: description }, status: status
    end
  end
end
