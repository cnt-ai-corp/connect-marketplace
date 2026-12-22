module ConnectMarket
  module SellerTools
    class RemovePhoto < Spree::AgentTool
      tool_name 'remove_photo'
      title 'Remove a photo'
      description 'Remove one photo from one of this shop\'s products. Get media_id from the media list in get_product. ' \
                  'To replace a photo, add the new one first with add_photo, then remove the old one here. ' \
                  'The other photos stay.'
      permission 'write_products'
      mutating!
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :catalog

      param :product_id, required: true, description: 'The product id, such as prod_… from list_products.'
      param :media_id, required: true, description: 'The photo id, from the media in get_product.'

      def call(product_id:, media_id:)
        path = "/api/v3/seller/products/#{ERB::Util.url_encode(product_id.to_s)}/media/#{ERB::Util.url_encode(media_id.to_s)}"
        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(method: :delete, path: path)
        return { error: response.error_message } unless response.success?

        { removed: media_id.to_s }
      end

      def summary(arguments)
        "Remove photo #{arguments[:media_id]} from product #{arguments[:product_id]}"
      end
    end
  end
end
