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
      # Nil only for contracts opened before programs existed.
      validates :program, inclusion: { in: Client::PROGRAMS }, allow_nil: true

      before_create :use_seller_connection

      # Not received is still waiting: the seller said so, and the contract stays open.
      WAITING_DOWN_PAYMENT_STATES = %w[awaiting not_received].freeze

      scope :waiting_for_down_payment, -> { where(state: 'signed', down_payment_state: WAITING_DOWN_PAYMENT_STATES) }

      # The buyer has signed, but the first payment to the seller is not yet confirmed.
      def waiting_for_down_payment?
        state == 'signed' && WAITING_DOWN_PAYMENT_STATES.include?(down_payment_state)
      end

      # The seller may already hold the buyer's money, also after a "received" answer that has not yet completed the contract.
      def down_payment_in_progress? = state == 'signed' && (WAITING_DOWN_PAYMENT_STATES + %w[received]).include?(down_payment_state)

      # Read live from the gateway for a completed contract and never stored
      # here. Nil when the contract is not completed or the gateway cannot answer now.
      def summary
        return nil unless state == 'completed'

        Client.current&.summary(operation_id)
      rescue Client::Error
        nil
      end

      # The gateway refused to show this contract for good. Staff hear about it
      # once; an earlier problem on the contract is kept, as it is the first cause.
      def gateway_refused!(source:)
        return unless attention.nil?

        update!(attention: 'gateway_refused')
        Rails.error.report(Client::Error.new('Installments gateway refused to show the contract'),
                           handled: true, context: { operation_id: }, source:)
      end

      # Marks a contract that people must settle, and tells staff at once. An
      # earlier problem is kept, as it is the first cause, so this reports once.
      def needs_staff!(reason, source:)
        return unless attention.nil?

        update!(attention: reason)
        Rails.error.report(Client::Error.new("Installment needs attention: #{reason}"),
                           handled: true, context: { operation_id: }, source:)
      end

      private

      def use_seller_connection
        self.installment_connection ||= Account.find_by(seller_id:)&.current_connection
      end
    end
  end
end
