module ConnectMarket
  module Installments
    # One contract with the gateway, for one payment session. Its state
    # follows the gateway, and only ConnectMarket::Installments::Sync changes it.
    class Operation < ApplicationRecord
      self.table_name = 'connect_installment_operations'

      belongs_to :payment_session, class_name: 'Spree::PaymentSession', optional: true
      belongs_to :seller, class_name: 'Spree::Seller'
      belongs_to :installment_connection, class_name: 'ConnectMarket::Installments::Connection', optional: true

      validates :operation_id, presence: true, uniqueness: true
      validates :fingerprint, presence: true
      validates :state, inclusion: { in: Client::STATES }

      before_create :use_seller_connection

      private

      def use_seller_connection
        self.installment_connection ||= Account.find_by(seller_id:)&.current_connection
      end
    end
  end
end
