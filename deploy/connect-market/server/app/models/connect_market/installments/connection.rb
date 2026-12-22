module ConnectMarket
  module Installments
    # The keys the gateway issued to one shop. An order keeps the connection
    # that created it, so a revoked connection keeps no keys.
    class Connection < ApplicationRecord
      self.table_name = 'connect_installment_connections'

      MODES = %w[test live].freeze
      # Operation states after which the gateway will not change the contract.
      FINAL_STATES = %w[canceled expired declined returned].freeze

      # Without an encryption key the keys would be stored as plain text.
      def self.encryption_ready?
        Rails.configuration.active_record.encryption[:primary_key].present?
      end

      encrypts :api_key, :webhook_secret if encryption_ready?

      belongs_to :seller, class_name: 'Spree::Seller'
      has_many :operations, class_name: 'ConnectMarket::Installments::Operation',
                            foreign_key: :installment_connection_id, inverse_of: :installment_connection

      validates :connection_id, :merchant_id, presence: true
      validates :connection_id, uniqueness: true
      validates :mode, inclusion: { in: MODES }
      validate :keys_are_encrypted

      scope :active, -> { where(revoked_at: nil) }

      def active? = revoked_at.nil? && api_key.present?

      def live? = mode == 'live'

      # A purchase still open at the gateway, paid and not yet handed over, or
      # a return whose outcome is not known yet.
      def unfinished_operations?
        refund_requested = Spree::Refund.joins(:payment).where(status: 'requested').where.not(transaction_id: nil)
                                        .select('spree_payments.response_code')
        operations.where.not(state: FINAL_STATES + %w[completed])
                  .or(operations.where(state: 'completed', handover_confirmed_at: nil))
                  .or(operations.where(operation_id: refund_requested))
                  .exists?
      end

      private

      def keys_are_encrypted
        return unless api_key.present? || webhook_secret.present?
        return if self.class.encryption_ready?

        errors.add(:base, I18n.t('connect_market.errors.installments.encryption_missing'))
      end
    end
  end
end
