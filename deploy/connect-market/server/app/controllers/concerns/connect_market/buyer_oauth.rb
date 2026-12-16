require 'uri'

module ConnectMarket
  # Buyer OAuth: an AI app acts for a shopper through the Store API. The
  # shopper approves on the storefront, and the grant carries one scope.
  #
  # Order on Spree::Api::V3::Oauth::AuthorizationsController#new: T06's
  # AdminReturnTo::AuthorizeRemembersConsent is prepended first and this
  # module second, so this one runs first. A store-resource request goes to
  # the storefront before T06 or the dashboard redirect can see it.
  module BuyerOauth
    SCOPE = 'shop'.freeze

    # The audience a new buyer grant names, and the older one it replaces.
    RESOURCE_KEYS = %i[store_mcp store].freeze

    # @return [Array<String>] every path a buyer token may be issued for
    def self.resource_paths
      Spree::Api::Oauth.resources.values_at(*RESOURCE_KEYS).compact
    end

    # @param value [String, URI, nil] a `resource` indicator or a full URL
    def self.buyer_resource?(value)
      resource_paths.include?(URI.parse(value.to_s).path)
    rescue URI::InvalidURIError
      false
    end

    # Doorkeeper's optional scopes are rebuilt from staff keys on every
    # refresh. Buyers get `shop` added to that list only; the staff list
    # itself stays unchanged, so the admin consent cannot offer `shop`.
    module ScopesWithShop
      def refresh_scopes!
        super

        ::Doorkeeper.config.instance_variable_set(
          :@optional_scopes,
          ::Doorkeeper::OAuth::Scopes.from_array(staff_scope_keys + [SCOPE])
        )
      end
    end

    module AuthorizeRoutesBuyers
      def new
        if buyer_resource_requested?
          redirect_to buyer_consent_url, allow_other_host: true
          return
        end

        super
      end

      private

      def buyer_resource_requested?
        BuyerOauth.buyer_resource?(params[:resource])
      end

      def buyer_consent_url
        query = params.permit(*Spree::Api::V3::Oauth::AuthorizationsController::FORWARDED_PARAMETERS).
                to_h.compact_blank.to_query

        "#{ENV.fetch('CONNECT_STOREFRONT_URL', request.base_url)}/ru/ru/account/agents/authorize?#{query}"
      end
    end

    # The document is built upstream for every resource. Only the store
    # resource changes here: its scope is `shop`, and its documentation
    # link points at this origin.
    #
    # The `resource` of a buyer document is the buyer MCP URL itself: ConnectWorker
    # and other RFC 9728 clients refuse a sign-in meant for another address.
    module MetadataScopesPerResource
      def show
        super
        return unless %w[store store_mcp].include?(params[:resource_key]) && response.status == 200

        document = JSON.parse(response.body)
        document['resource'] = Spree::Api::Oauth.resource_identifier(:store_mcp, request.base_url)
        document['scopes_supported'] = [SCOPE]
        document['resource_documentation'] = Spree::Api::Oauth.resource_identifier(:store_mcp, request.base_url)
        response.body = document.to_json
      end
    end

    # RFC 8414: tells a client where it can register itself (RFC 7591).
    module RegistrationEndpoint
      def show
        super
        return unless response.status == 200

        document = JSON.parse(response.body)
        document['registration_endpoint'] = "#{request.base_url}/oauth/register"
        response.body = document.to_json
      end
    end

    def self.install!
      scopes = Spree::Api::Oauth.singleton_class
      scopes.prepend(ScopesWithShop) unless scopes.ancestors.include?(ScopesWithShop)
      Spree::Api::Oauth.refresh_scopes!

      authorizations = Spree::Api::V3::Oauth::AuthorizationsController
      unless authorizations.ancestors.include?(AuthorizeRoutesBuyers)
        authorizations.prepend(AuthorizeRoutesBuyers)
      end

      metadata = Spree::Api::V3::Oauth::MetadataController
      metadata.prepend(MetadataScopesPerResource) unless metadata.ancestors.include?(MetadataScopesPerResource)

      server_metadata = Spree::Api::V3::Oauth::ServerMetadataController
      server_metadata.prepend(RegistrationEndpoint) unless server_metadata.ancestors.include?(RegistrationEndpoint)
    end
  end
end
