module ConnectMarket
  # The claim on a reference a buyer got from a seller's website. The chat
  # message and the order share the reference, so a repeated request finds the
  # same order instead of making a second one.
  class SiteOrder < ApplicationRecord
    self.table_name = 'connect_site_orders'

    REFERENCE_FORMAT = /\A[A-Z0-9-]{6,20}\z/
    MESSENGERS = %w[whatsapp telegram].freeze

    belongs_to :seller_site, class_name: 'ConnectMarket::SellerSite'
    belongs_to :order, class_name: 'Spree::Order', optional: true

    validates :reference, presence: true, format: { with: REFERENCE_FORMAT }, uniqueness: { scope: :seller_site_id }
    validates :messenger, inclusion: { in: MESSENGERS }
  end
end
