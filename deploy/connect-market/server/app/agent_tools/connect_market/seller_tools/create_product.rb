module ConnectMarket
  module SellerTools
    class CreateProduct < Spree::AgentTool
      tool_name 'create_product'
      title 'Create a product'
      description 'Create a product in this shop. A product with no variants takes one price. A product with variants ' \
                  'takes a variant list: each variant has options such as {"size": "L", "color": "grey"}, a price, ' \
                  'an optional sku and stock. A variant without a price uses the price argument. Prices are decimal ' \
                  'strings such as "1990.00". Stock goes to this seller\'s default stock location. Names of options ' \
                  'and values must already exist: see list_catalog_options. Created as a draft. Call set_product_status ' \
                  'with status active to put it on sale: on this shop\'s own site at once, on the marketplace after staff approve.'
      permission 'write_products'
      mutating!
      additive!
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :catalog

      param :name, required: true, description: 'The product name.'
      param :price, description: 'The price as a decimal string, such as "1990.00". Required without variants.'
      param :currency, description: 'Three-letter currency code. Defaults to RUB.'
      param :description, description: 'What the product is.'
      param :slug, description: 'The address part of the product page, such as "hand-thrown-mug".'
      param :meta_title, description: 'The page title for search engines.'
      param :meta_description, description: 'The short description for search engines.'
      param :product_type_id, description: 'A product type id from list_catalog_options.'
      param :variants, type: :array, items: :object,
                       description: 'The variants, such as [{"options": {"size": "L"}, "price": "1990.00", "sku": "MUG-L", ' \
                                    '"stock": 5}]. Each option name and value must already exist.'

      def call(name:, price: nil, currency: nil, description: nil, slug: nil, meta_title: nil, meta_description: nil,
               product_type_id: nil, variants: nil)
        currency = currency.presence&.to_s || 'RUB'
        return { error: 'Give a price, or variants that each have one.' } if price.blank? && variants.blank?

        body = {
          name: name.to_s, description: description&.to_s, slug: slug&.to_s, meta_title: meta_title&.to_s,
          meta_description: meta_description&.to_s, product_type_id: product_type_id&.to_s
        }.compact
        body.merge!(variants_body(variants, price, currency)) if variants.present?
        body[:prices] = [{ amount: price.to_s, currency: currency }] if variants.blank?

        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(
          method: :post, path: '/api/v3/seller/products', body: body
        )
        return { error: response.error_message } unless response.success?

        { product: response.data.slice('id', 'name', 'status', 'price') }
      rescue ArgumentError => error
        { error: error.message }
      end

      def summary(arguments)
        "Create product #{arguments[:name]}"
      end

      private

      def variants_body(variants, default_price, currency)
        location = variants.any? { |variant| variant.is_a?(Hash) && variant.stringify_keys['stock'] } ? default_stock_location : nil

        { variants: variants.map { |variant| build_variant(variant, default_price, currency, location) } }
      end

      def build_variant(variant, default_price, currency, location)
        raise ArgumentError, 'Each variant must be an object.' unless variant.is_a?(Hash)

        variant = variant.stringify_keys
        amount = variant['price'].presence || default_price
        raise ArgumentError, 'Each variant needs a price, or give the price argument.' if amount.blank?

        built = {
          options: options_for(variant['options']),
          prices: [{ amount: amount.to_s, currency: currency }]
        }
        built[:sku] = variant['sku'].to_s if variant['sku'].present?
        built[:stock_levels] = [stock_level(variant['stock'], location)] unless variant['stock'].nil?
        built
      end

      def options_for(options)
        return [] unless options.is_a?(Hash)

        options.map { |name, value| { name: name.to_s, value: value.to_s } }
      end

      def stock_level(count, location)
        raise ArgumentError, 'This seller has no stock location to hold stock.' if location.nil?

        { stock_location_id: location, count_on_hand: Integer(count) }
      end

      def default_stock_location
        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(
          method: :get, path: '/api/v3/seller/stock_locations'
        )
        return nil unless response.success?

        locations = Array(response.data)
        (locations.find { |location| location['default'] } || locations.first)&.dig('id')
      end
    end
  end
end
