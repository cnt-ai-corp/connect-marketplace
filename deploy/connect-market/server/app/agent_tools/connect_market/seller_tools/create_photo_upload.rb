module ConnectMarket
  module SellerTools
    class CreatePhotoUpload < Spree::AgentTool
      PHOTO_TYPES = %w[image/jpeg image/png image/webp].freeze

      tool_name 'create_photo_upload'
      title 'Prepare a photo upload'
      description 'First step of adding a photo. Reserves an upload for one image (JPEG, PNG or WebP) and returns ' \
                  'upload.url, upload.method and upload.headers. Send the file bytes there with exactly those ' \
                  'values, then give signed_id to add_photo. The server never fetches a picture from a link.'
      permission 'write_seller_profile'
      mutating!
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :catalog

      param :filename, required: true, description: 'The file name, such as "mug-front.jpg".'
      param :content_type, required: true, description: 'image/jpeg, image/png or image/webp.'
      param :byte_size, type: :integer, description: 'The file size in bytes.'
      param :checksum, description: 'The base64 MD5 digest of the file, if you have it.'

      def call(filename:, content_type:, byte_size: nil, checksum: nil)
        return { error: 'Photos must be image/jpeg, image/png or image/webp.' } unless PHOTO_TYPES.include?(content_type.to_s)

        body = { filename: filename.to_s, content_type: content_type.to_s, byte_size: byte_size, checksum: checksum&.to_s }.compact
        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(
          method: :post, path: '/api/v3/seller/files', body: body
        )
        return { error: response.error_message } unless response.success?

        response.data.slice('signed_id', 'expires_at', 'upload')
      end

      def summary(arguments)
        "Prepare a photo upload for #{arguments[:filename]}"
      end
    end
  end
end
