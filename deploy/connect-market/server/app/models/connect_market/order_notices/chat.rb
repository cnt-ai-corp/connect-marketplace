module ConnectMarket
  module OrderNotices
    class Chat < ApplicationRecord
      self.table_name = 'connect_order_notice_chats'

      LINK_TTL = 24.hours

      belongs_to :store, class_name: 'Spree::Store'
      has_many :notices, class_name: 'ConnectMarket::OrderNotices::Notice', foreign_key: :chat_id, inverse_of: :chat,
                         dependent: :destroy

      scope :active, -> { where.not(linked_at: nil).where(revoked_at: nil) }

      def self.issue_link!(store:)
        code = SecureRandom.urlsafe_base64(24)
        create!(store:, link_code_digest: digest(code), link_expires_at: LINK_TTL.from_now)
        code
      end

      def self.link!(code:, chat_id:, title:)
        transaction do
          pending = lock.find_by(link_code_digest: digest(code))
          next nil unless pending && pending.link_expires_at.future?

          existing = active.find_by(store_id: pending.store_id, chat_id: chat_id.to_s)
          if existing
            pending.destroy!
            next existing
          end

          pending.update!(chat_id: chat_id.to_s, title:, linked_at: Time.current, link_code_digest: nil)
          pending
        end
      end

      def self.digest(code)
        Digest::SHA256.hexdigest(code.to_s)
      end
      private_class_method :digest

      def active?
        linked_at.present? && revoked_at.nil?
      end
    end
  end
end
