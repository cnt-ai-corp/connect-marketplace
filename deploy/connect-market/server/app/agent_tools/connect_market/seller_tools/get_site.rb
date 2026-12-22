module ConnectMarket
  module SellerTools
    class GetSite < Spree::AgentTool
      tool_name 'get_site'
      title 'Get my site'
      description 'Read this seller\'s own website: its domain, its address, its texts and contacts (settings) and its ' \
                  'sections. Errors if the seller has no site.'
      permission 'read_seller_profile'
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :site

      def call
        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(
          method: :get, path: '/api/v3/seller/connect/site'
        )
        return { error: response.error_message } unless response.success?

        response.data
      end

      def summary(_arguments)
        'Read my site'
      end
    end
  end
end
