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
        URI.parse(params[:resource].to_s).path == Spree::Api::Oauth.resources[:store]
      rescue URI::InvalidURIError
        false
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
    module MetadataScopesPerResource
      def show
        super
        return unless params[:resource_key] == 'store' && response.status == 200

        document = JSON.parse(response.body)
        document['scopes_supported'] = [SCOPE]
        document['resource_documentation'] = "#{request.base_url}/"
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
    end
  end
end
