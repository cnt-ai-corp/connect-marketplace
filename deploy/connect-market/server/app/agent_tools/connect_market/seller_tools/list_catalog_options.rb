module ConnectMarket
  module SellerTools
    class ListCatalogOptions < Spree::AgentTool
      tool_name 'list_catalog_options'
      title 'List catalogue options'
      description 'List what a product can be built from: the product types, the option types and their values ' \
                  '(such as size or colour), and this seller\'s stock locations. Use these names and ids in ' \
                  'create_product and update_variant. A list this key may not read comes back as null.'
      permission 'read_products'
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :catalog

      def call
        {
          product_types: list('/api/v3/seller/product_types', %w[id name option_type_labels]),
          option_types: option_types,
          stock_locations: list('/api/v3/seller/stock_locations', %w[id name default active])
        }
      end

      def summary(_arguments)
        'List catalogue options'
      end

      private

      def option_types
        response = dispatch('/api/v3/seller/option_types', params: { expand: 'option_values' })
        return nil unless response.success?

        Array(response.data).map do |option_type|
          option_type.slice('name', 'label').merge(
            'values' => Array(option_type['option_values']).map { |value| value.slice('name', 'label') }
          )
        end
      end

      def list(path, fields)
        response = dispatch(path)
        return nil unless response.success?

        Array(response.data).map { |item| item.slice(*fields) }
      end

      def dispatch(path, params: {})
        ConnectMarket::SellerMcp::ApiDispatch.new(context).call(method: :get, path: path, params: params)
      end
    end
  end
end
