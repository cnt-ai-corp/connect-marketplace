module ConnectMarket
  module SellerTools
    class AddPhoto < Spree::AgentTool
      tool_name 'add_photo'
      title 'Add a photo'
      description 'Attach a photo to one of this shop\'s products. Pass the signed_id that create_photo_upload gave ' \
                  'after its bytes were uploaded, and an optional alt text. Other photos of the product stay.'
      permission 'write_products'
      mutating!
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :catalog

      param :product_id, required: true, description: 'The product id, such as prod_… from list_products.'
      param :signed_id, required: true, description: 'The signed_id from create_photo_upload.'
      param :alt, description: 'What the photo shows, for screen readers and search engines.'

      def call(product_id:, signed_id:, alt: nil)
        media = { signed_id: signed_id.to_s, alt: alt&.to_s }.compact
        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(
          method: :patch, path: "/api/v3/seller/products/#{ERB::Util.url_encode(product_id.to_s)}",
          body: { media: [media] }
        )
        return { error: response.error_message } unless response.success?

        { product: response.data.slice('id', 'name', 'status', 'price') }
      end

      def summary(arguments)
        "Add a photo to product #{arguments[:product_id]}"
      end
    end
  end
end
