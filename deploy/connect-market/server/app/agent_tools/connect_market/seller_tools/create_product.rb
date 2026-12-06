module ConnectMarket
  module SellerTools
    class CreateProduct < Spree::AgentTool
      tool_name 'create_product'
      title 'Create a product'
      description 'Create a product in this shop with one price. The price is a decimal string such as "1990.00". ' \
                  'The product is not on sale until the marketplace approves it.'
      permission 'write_products'
      mutating!
      additive!
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :catalog

      param :name, required: true, description: 'The product name.'
      param :price, required: true, description: 'The price as a decimal string, such as "1990.00".'
      param :currency, description: 'Three-letter currency code. Defaults to RUB.'
      param :description, description: 'What the product is.'

      def call(name:, price:, currency: nil, description: nil)
        body = {
          name: name.to_s,
          description: description&.to_s,
          prices: [{ amount: price.to_s, currency: currency.presence&.to_s || 'RUB' }]
        }.compact

        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(
          method: :post, path: '/api/v3/seller/products', body: body
        )
        return { error: response.error_message } unless response.success?

        { product: response.data.slice('id', 'name', 'status', 'price') }
      end

      def summary(arguments)
        "Create product #{arguments[:name]}"
      end
    end
  end
end
