module ConnectMarket
  module BuyerTools
    class ListCategories < Base
      tool_name 'list_categories'
      title 'List categories'
      description 'List the shop categories, or the sub-categories of one with parent_id. Each result has id and name. ' \
                  'Pass an id to search_products as category_id.'

      param :parent_id, description: 'The category id whose sub-categories to list.'

      def call(parent_id: nil)
        filters = { parent_id_eq: parent_id.to_s.presence }.compact
        response = api(:get, '/api/v3/store/categories', params: { q: filters, limit: 100 })
        return { error: response.error_message } unless response.success?

        { categories: Array(response.data).map { |category| category.slice('id', 'name', 'permalink') } }
      end
    end
  end
end
