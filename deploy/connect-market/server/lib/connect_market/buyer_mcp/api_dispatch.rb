module ConnectMarket
  module BuyerMcp
    # Runs a Store API call for a buyer tool. The buyer's own OAuth bearer
    # goes with it, so the Store API acts as that customer and refuses
    # anything a customer may not do. The store's publishable key goes too,
    # because the Store API needs it on every request.
    class ApiDispatch < Spree::AgentTools::ApiDispatch
      private

      def forwarded
        {
          'HTTP_AUTHORIZATION' => @context.request_headers['HTTP_AUTHORIZATION'],
          'HTTP_HOST' => @context.request_headers['HTTP_HOST'],
          'HTTP_X_SPREE_API_KEY' => storefront_key
        }.compact
      end

      def storefront_key
        @context.store.api_keys.publishable.active.first&.token
      end
    end
  end
end
