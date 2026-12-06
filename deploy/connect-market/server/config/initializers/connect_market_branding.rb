# Connect Market wording for the API and the admin MCP server, which Spree
# ships with its own name. Every change is a prepend, so nothing under spree/
# changes. Only text values change: identifiers such as X-Spree-Api-Key,
# Spree::Product and @spree/sdk are API contract names and stay as they are.
module ConnectMarket
  module Branding
    MARKET_URL = 'https://market.cnt.me'.freeze
    SPREE_URL = %r{https://spreecommerce\.org[^\s>"]*}
    BRAND_WORD = /(?<![\w@\-\/:.])Spree(?![\w\-:]|::)/

    module_function

    def rebrand(text)
      return nil if text.nil?

      text.gsub('Spree Commerce', 'Connect Market')
          .gsub('Spree admin', 'Connect Market admin')
          .gsub(BRAND_WORD, 'Connect Market')
    end

    def rebrand_urls(text)
      text.gsub(SPREE_URL, MARKET_URL)
    end

    def rebrand_json(value)
      case value
      when Hash then value.transform_values { |item| rebrand_json(item) }
      when Array then value.map { |item| rebrand_json(item) }
      when String then rebrand_urls(rebrand(value))
      else value
      end
    end

    # A body that is not JSON (an empty 404, for example) is left alone.
    def rebrand_response_body(response)
      response.body = rebrand_json(JSON.parse(response.body)).to_json
    rescue JSON::ParserError
      nil
    end

    module McpServerIdentity
      def initialize(**kwargs)
        kwargs[:name] = 'connect-market-admin'
        kwargs[:title] = kwargs[:title].to_s.sub('(Spree admin)', '(Connect Market admin)')
        kwargs[:instructions] = ConnectMarket::Branding.rebrand(kwargs[:instructions])
        super(**kwargs)
      end
    end

    module McpUnauthenticatedMessage
      private

      def refuse_unauthenticated
        response.headers['WWW-Authenticate'] = oauth_challenge

        render json: {
          jsonrpc: '2.0',
          id: nil,
          error: {
            code: -32_001,
            message: 'Sign in to Connect Market to continue. Your client will offer that when ' \
                     'it reads the challenge on this response. An API key is not accepted here — ' \
                     "an agent acts for a person and carries that person's own permissions."
          }
        }, status: :unauthorized
      end
    end

    module DiscoveryBody
      def index
        super
        ConnectMarket::Branding.rebrand_response_body(response)
      end

      def show
        super
        ConnectMarket::Branding.rebrand_response_body(response)
      end
    end

    module ServiceLinkHeaders
      private

      def set_service_links
        super
        link = response.headers['Link']
        response.headers['Link'] = ConnectMarket::Branding.rebrand_urls(link) if link.present?
      end
    end

    module ProtectedResourceBody
      def show
        super
        ConnectMarket::Branding.rebrand_response_body(response)
      end
    end
  end
end

Rails.application.config.to_prepare do
  brand = lambda do |target, mod|
    target.prepend(mod) unless target.ancestors.include?(mod)
  end

  if defined?(Spree::Mcp::Server::AdminServer)
    brand.call(Spree::Mcp::Server::AdminServer, ConnectMarket::Branding::McpServerIdentity)
  end

  if defined?(Spree::Api::V3::Admin::McpController)
    brand.call(Spree::Api::V3::Admin::McpController, ConnectMarket::Branding::McpUnauthenticatedMessage)
  end

  if defined?(Spree::Api::V3::DiscoveryController)
    brand.call(Spree::Api::V3::DiscoveryController, ConnectMarket::Branding::DiscoveryBody)
  end

  if defined?(Spree::Api::V3::ServiceLinks)
    brand.call(Spree::Api::V3::ServiceLinks, ConnectMarket::Branding::ServiceLinkHeaders)
  end

  if defined?(Spree::Api::V3::Oauth::MetadataController)
    brand.call(Spree::Api::V3::Oauth::MetadataController, ConnectMarket::Branding::ProtectedResourceBody)
  end
end
