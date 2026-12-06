module ConnectMarket
  module SellerTools
    class ListProducts < Spree::AgentTool
      tool_name 'list_products'
      title 'List products'
      description "List this shop's products, 25 per page, optionally filtered by part of the name. Each result " \
                  'has id, name, status and price (a string). Pass an id to get_product or update_product.'
      permission 'read_products'
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :catalog

      param :query, description: 'Part of the product name to search for.'
      param :page, type: :integer, description: 'Page number, starting at 1.'

      def call(query: nil, page: nil)
        params = { limit: 25, page: [page.to_i, 1].max }
        params[:q] = { name_cont: query.to_s.strip } if query.to_s.strip.present?

        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(
          method: :get, path: '/api/v3/seller/products', params: params
        )
        return { error: response.error_message } unless response.success?

        {
          products: Array(response.data).map { |product| product.slice('id', 'name', 'status', 'price') },
          meta: response.meta
        }.compact
      end
    end
  end
end
