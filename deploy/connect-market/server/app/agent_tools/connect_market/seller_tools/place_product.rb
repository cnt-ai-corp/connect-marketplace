module ConnectMarket
  module SellerTools
    class PlaceProduct < Spree::AgentTool
      tool_name 'place_product'
      title 'Place a product'
      description 'Choose where a product of this shop is shown. own_site puts it on this seller\'s website; ' \
                  'section_ids picks its sections there. marketplace asks for a place on the marketplace, which ' \
                  'staff decide. Only the fields you pass change.'
      permission 'write_products'
      mutating!
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :site

      param :id, required: true, description: 'The product id, such as prod_… from list_products.'
      param :own_site, type: :boolean, description: 'true to show the product on this seller\'s website.'
      param :marketplace, type: :boolean, description: 'true to ask the marketplace to list the product.'
      param :section_ids, type: :array, items: :string,
                          description: 'The website sections to show the product in. Replaces this site\'s sections only.'

      def call(id:, own_site: nil, marketplace: nil, section_ids: nil)
        body = { own_site: own_site, marketplace: marketplace, section_ids: section_ids }.compact
        return { error: 'Give own_site, marketplace or section_ids.' } if body.empty?

        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(
          method: :put, path: "/api/v3/seller/connect/products/#{ERB::Util.url_encode(id.to_s)}/placement", body: body
        )
        return { error: response.error_message } unless response.success?

        response.data
      end

      def summary(arguments)
        "Place product #{arguments[:id]}"
      end
    end
  end
end
