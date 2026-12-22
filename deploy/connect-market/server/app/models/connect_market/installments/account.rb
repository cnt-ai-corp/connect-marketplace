module ConnectMarket
  module Installments
    # A seller's agreement with the installment partner. Only an approved,
    # enabled account with a merchant id can sell in installments.
    class Account < ApplicationRecord
      self.table_name = 'connect_installment_accounts'

      STATUSES = %w[none pending approved suspended].freeze

      belongs_to :seller, class_name: 'Spree::Seller'
      # Orders created from now on use this connection; older ones keep theirs.
      belongs_to :current_connection, class_name: 'ConnectMarket::Installments::Connection', optional: true

      normalizes :merchant_id, with: ->(value) { value.presence }

      validates :status, inclusion: { in: STATUSES }
      validates :seller_id, uniqueness: true
      validates :merchant_id, uniqueness: true, allow_nil: true

      def approved? = status == 'approved'

      def usable? = approved? && enabled? && merchant_id.present?

      # A test shop must not show to everybody, even when the audience is live.
      def test_connection_for_live_audience?
        Audience.current_mode == 'live' && current_connection.present? && !current_connection.live?
      end
    end
  end
end
