module ConnectMarket
  module SellerTools
    class UpdateVariant < Spree::AgentTool
      tool_name 'update_variant'
      title 'Update a variant'
      description 'Change the price, currency, stock or sku of one variant of this shop\'s product. The other variants ' \
                  'stay as they are. Without a currency the variant keeps its current one. Stock goes to this ' \
                  'seller\'s default stock location. Pass product_id and variant_id from get_product.'
      permission 'write_products'
      mutating!
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :catalog

      param :product_id, required: true, description: 'The product id, such as prod_… from list_products.'
      param :variant_id, required: true, description: 'The variant id, from the variants in get_product.'
      param :price, description: 'The new price as a decimal string, such as "1990.00".'
      param :currency, description: 'Three-letter currency code for the new price.'
      param :stock, type: :integer, description: 'Units on this seller\'s default stock location.'
      param :sku, description: 'The new SKU.'

      # The write replaces every price and stock level the variant has, so the
      # read has to return them all. Without them the write would delete data.
      def call(product_id:, variant_id:, price: nil, currency: nil, stock: nil, sku: nil)
        return { error: 'Give at least one of price, stock or sku to change.' } if price.nil? && stock.nil? && sku.nil?
        return { error: 'Give a price with a currency.' } if currency.present? && price.nil?

        product_path = "/api/v3/seller/products/#{ERB::Util.url_encode(product_id.to_s)}"
        read = api.call(method: :get, path: product_path, params: { expand: 'variants.prices,variants.stock_levels' })
        return { error: read.error_message } unless read.success?

        variants = Array(read.data['variants'])
        target = variants.find { |variant| variant['id'] == variant_id.to_s }
        return { error: 'This product has no variant with that id.' } if target.nil?
        return { error: 'The product read has no prices for this variant. Nothing was changed.' } if !price.nil? && !target.key?('prices')
        if !stock.nil? && !target.key?('stock_levels')
          return { error: 'The product read has no stock levels for this variant. Nothing was changed.' }
        end

        price_currency = currency.presence&.to_s || default_currency(target)
        changed = variant_change(target, price: price, price_currency: price_currency, stock: stock, sku: sku)
        return changed if changed.key?(:error)

        payload = variants.map { |variant| variant['id'] == variant_id.to_s ? changed : { id: variant['id'] } }
        response = api.call(method: :patch, path: product_path, body: { variants: payload })
        return { error: response.error_message } unless response.success?

        {
          product_id: product_id.to_s, variant_id: variant_id.to_s,
          changed: { sku: sku, stock: stock, price: price && { amount: price.to_s, currency: price_currency } }.compact
        }
      end

      def summary(arguments)
        "Update variant #{arguments[:variant_id]} of product #{arguments[:product_id]}"
      end

      private

      def api
        ConnectMarket::SellerMcp::ApiDispatch.new(context)
      end

      def variant_change(target, price:, price_currency:, stock:, sku:)
        change = { id: target['id'] }
        change[:sku] = sku.to_s unless sku.nil?

        unless price.nil?
          prices = base_prices(target)
          return { error: 'The product read does not say which prices are base prices. Nothing was changed.' } if prices.nil?

          change[:prices] = prices_with(prices, price.to_s, price_currency)
        end
        return change if stock.nil?

        location = default_stock_location
        return { error: 'This seller has no stock location to hold stock.' } if location.nil?

        change[:stock_levels] = stock_levels_with(target, location, stock)
        change
      end

      # Price-list prices are not the variant's own price, so they are never sent back.
      # Returns nil when the read does not say which price is which.
      def base_prices(target)
        prices = Array(target['prices'])
        return nil unless prices.all? { |price| price.key?('price_list_id') }

        prices.select { |price| price['price_list_id'].nil? }
      end

      # Without a currency the variant keeps the currency of its first base price.
      def default_currency(target)
        base_prices(target)&.first&.dig('currency') || 'RUB'
      end

      # Every base price goes back, with its old compare-at amount, so the
      # write changes only the amount in the chosen currency.
      def prices_with(prices, amount, currency)
        rows = prices.map do |price|
          { currency: price['currency'], amount: price['amount'], compare_at_amount: price['compare_at_amount'] }
        end

        row = rows.find { |existing| existing[:currency] == currency }
        if row
          row[:amount] = amount
        else
          rows << { currency: currency, amount: amount, compare_at_amount: nil }
        end
        rows
      end

      # Every stock level goes back, so the write changes only the default location.
      def stock_levels_with(target, location, count)
        rows = Array(target['stock_levels']).map do |level|
          { stock_location_id: level['stock_location_id'], count_on_hand: level['count_on_hand'],
            backorderable: level['backorderable'] }
        end

        row = rows.find { |existing| existing[:stock_location_id] == location }
        if row
          row[:count_on_hand] = count
        else
          rows << { stock_location_id: location, count_on_hand: count }
        end
        rows
      end

      def default_stock_location
        response = api.call(method: :get, path: '/api/v3/seller/stock_locations')
        return nil unless response.success?

        locations = Array(response.data)
        (locations.find { |location| location['default'] } || locations.first)&.dig('id')
      end
    end
  end
end
