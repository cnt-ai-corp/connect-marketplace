module ConnectMarket
  module SellerTools
    class UpdateSite < Spree::AgentTool
      tool_name 'update_site'
      title 'Update my site'
      description 'Change texts and contacts of this seller\'s own website. Pass settings with only the keys to change, ' \
                  'such as {"title": "My shop", "whatsapp": "79001234567"}. A key set to null is removed. Other keys ' \
                  'stay. Keys: title, description, hero_title, hero_text, announcement, whatsapp, telegram, instagram, ' \
                  'address, working_hours.'
      permission 'write_seller_profile'
      mutating!
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :site

      param :settings, type: :object, required: true,
                       description: 'The site texts and contacts to set, as a JSON object. A null value removes that key.'

      def call(settings:)
        return { error: 'Give at least one setting to change.' } unless settings.is_a?(Hash) && settings.any?

        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(
          method: :patch, path: '/api/v3/seller/connect/site', body: { settings: settings }
        )
        return { error: response.error_message } unless response.success?

        response.data
      end

      def summary(_arguments)
        'Update my site'
      end
    end
  end
end
