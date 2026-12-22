module ConnectMarket
  module Installments
    # A seller's pending sign-in with the gateway. Only a digest of the state
    # is stored, so the state in the browser cannot be read back from the database.
    class ConnectionRequest < ApplicationRecord
      self.table_name = 'connect_installment_connection_requests'

      TTL = 15.minutes

      encrypts :code_verifier if Connection.encryption_ready?

      belongs_to :seller, class_name: 'Spree::Seller'
      belongs_to :user, class_name: 'Spree::AdminUser'

      validates :state_digest, :code_verifier, :expires_at, presence: true
      validates :state_digest, uniqueness: true
      validates :request_id, uniqueness: true, allow_nil: true
      validate :code_verifier_is_encrypted

      def self.digest(state) = Digest::SHA256.hexdigest(state.to_s)

      def expired? = expires_at <= Time.current

      def used? = used_at.present?

      # Marks the request used before the code is exchanged, so a code is
      # exchanged at most once even when two callbacks race.
      def claim!
        with_lock do
          next false if used? || expired?

          update!(used_at: Time.current)
          true
        end
      end

      private

      def code_verifier_is_encrypted
        return if Connection.encryption_ready?

        errors.add(:base, I18n.t('connect_market.errors.installments.encryption_missing'))
      end
    end
  end
end
