module ConnectMarket
  module SellerMcp
    # Runs a Seller API call for a seller tool. The caller's own key and seller
    # header are forwarded, so the Seller API does the authentication, tenancy
    # and permission checks, exactly as it does for any other client.
    class ApiDispatch < Spree::AgentTools::ApiDispatch
      SELLER_FORWARDED_HEADERS = (FORWARDED_HEADERS + %w[HTTP_X_SPREE_SELLER_ID]).freeze

      private

      def forwarded
        @context.request_headers.slice(*SELLER_FORWARDED_HEADERS)
      end
    end
  end
end
