module ConnectMarket
  module SellerTools
    class SaveSection < Spree::AgentTool
      tool_name 'save_section'
      title 'Save a site section'
      description 'Create or change a section of this seller\'s own website, such as a menu category. Without id it ' \
                  'creates one; with id it changes that section. A section shows only on this site, and its slug ' \
                  'becomes the address /catalog/<slug>.'
      permission 'write_products'
      mutating!
      audience :seller
      class_attribute :toolset, instance_accessor: false, default: :site

      param :name, required: true, description: 'The section name, such as "Mugs".'
      param :slug, required: true, description: 'The address part of the section, such as "mugs".'
      param :id, description: 'The section id, to change an existing section.'
      param :description, description: 'What the section holds.'
      param :meta_title, description: 'The page title for search engines.'
      param :meta_description, description: 'The short description for search engines.'

      def call(name:, slug:, id: nil, description: nil, meta_title: nil, meta_description: nil)
        body = { name: name.to_s, slug: slug.to_s, description: description&.to_s, meta_title: meta_title&.to_s,
                 meta_description: meta_description&.to_s }.compact
        path = '/api/v3/seller/connect/site/sections'
        method = :post
        if id.present?
          path = "#{path}/#{ERB::Util.url_encode(id.to_s)}"
          method = :patch
        end

        response = ConnectMarket::SellerMcp::ApiDispatch.new(context).call(method: method, path: path, body: body)
        return { error: response.error_message } unless response.success?

        response.data
      end

      def summary(arguments)
        "Save site section #{arguments[:name]}"
      end
    end
  end
end
