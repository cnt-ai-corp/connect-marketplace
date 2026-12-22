module ConnectMarket
  module Installments
    # A buyer's request from a seller's website. Its token is the only key the
    # result page may use, so it is long and random.
    class SiteRequest < ApplicationRecord
      self.table_name = 'connect_installment_requests'

      belongs_to :seller_site, class_name: 'ConnectMarket::SellerSite'
      belongs_to :order, class_name: 'Spree::Order', optional: true
      belongs_to :operation, class_name: 'ConnectMarket::Installments::Operation',
                             foreign_key: :connect_installment_operation_id, optional: true

      validates :key, presence: true, uniqueness: { scope: :seller_site_id }
      validates :token, presence: true, uniqueness: true
    end
  end
end
