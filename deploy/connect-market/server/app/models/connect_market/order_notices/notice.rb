module ConnectMarket
  module OrderNotices
    class Notice < ApplicationRecord
      self.table_name = 'connect_order_notices'

      belongs_to :order, class_name: 'Spree::Order'
      belongs_to :chat, class_name: 'ConnectMarket::OrderNotices::Chat', inverse_of: :notices
    end
  end
end
