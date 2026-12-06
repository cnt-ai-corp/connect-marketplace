module ConnectMarket
  module BuyerTools
    class SearchProducts < Base
      tool_name 'search_products'
      title 'Search products'
      description 'Search the catalogue. Returns up to 25 products with id, name, price, url and variant_id. ' \
                  'Pass variant_id to add_to_cart.'

      param :query, description: 'Words to search for, such as "desk lamp".'
      param :category_id, description: 'A category id from list_categories.'
      param :page, type: :integer, description: 'Page number, starting at 1.'

      def call(query: nil, category_id: nil, page: nil)
        filters = { search: query.to_s.strip.presence, in_category: category_id.to_s.presence }.compact
        response = api(:get, '/api/v3/store/products',
                       params: { q: filters, limit: 25, page: [page.to_i, 1].max })
        return { error: response.error_message } unless response.success?

        { products: Array(response.data).map { |product| product_summary(product) }, meta: response.meta }.compact
      end
    end
  end
end
