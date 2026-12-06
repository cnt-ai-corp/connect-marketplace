module ConnectMarket
  module BuyerTools
    class ListAddresses < Base
      tool_name 'list_addresses'
      title 'List my addresses'
      description "List the addresses in the buyer's address book. Each result has an id to pass to set_delivery as address_id."

      self.toolset = :orders

      def call
        response = api(:get, '/api/v3/store/customers/me/addresses', params: { limit: 50 })
        return { error: response.error_message } unless response.success?

        {
          addresses: Array(response.data).map do |address|
            address.slice('id', 'label', 'first_name', 'last_name', 'address1', 'address2', 'city',
                          'postal_code', 'state_code', 'country_code')
          end
        }
      end
    end
  end
end
