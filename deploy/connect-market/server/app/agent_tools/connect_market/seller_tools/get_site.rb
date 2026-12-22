module ConnectMarket
  module SellerTools
    class GetSite < Spree::AgentTool
      tool_name 'get_site'
      title 'Get my site'
      description 'Read this seller\'s own website: its domain, its address, its texts and contacts (settings), its ' \
                  'sections and its installment status (installments: status and enabled). Errors if the seller has no site.'
      permission 'read_seller_profile'
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :site

      def call
        dispatch = ConnectMarket::SellerMcp::ApiDispatch.new(context)
        response = dispatch.call(method: :get, path: '/api/v3/seller/connect/site')
        return { error: response.error_message } unless response.success?

        installments = dispatch.call(method: :get, path: '/api/v3/seller/connect/installments')
        return { error: installments.error_message } unless installments.success?

        response.data.merge('installments' => installments.data.slice('status', 'enabled'))
      end

      def summary(_arguments)
        'Read my site'
      end
    end
  end
end
