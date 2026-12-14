module ConnectMarket
  # A key that lets one seller member act for one seller from a server.
  # Only a digest of the token is stored, so the plaintext is shown once.
  class SellerApiKey < ApplicationRecord
    include Spree::PrefixedId
    has_prefix_id :skey

    self.table_name = 'connect_seller_api_keys'

    PREFIX = 'csk_'.freeze
    MAX_TOKEN_LENGTH = 100
    LAST_USED_WRITE_INTERVAL = 1.hour

    belongs_to :seller, class_name: 'Spree::Seller'
    belongs_to :user, class_name: 'Spree::AdminUser'
    belongs_to :revoked_by, class_name: 'Spree::AdminUser', optional: true

    attr_reader :plaintext_token

    scope :active, -> { where(revoked_at: nil).where('expires_at IS NULL OR expires_at > ?', Time.current) }

    before_validation :generate_token, on: :create

    validates :name, presence: true, length: { maximum: 100 }
    validate :scopes_are_grantable_to_seller
    validate :scopes_unchanged, on: :update
    validate :user_is_seller_member, on: :create
    validate :expires_in_future, on: :create

    def self.authenticate(token)
      return nil unless token.is_a?(String)
      return nil unless token.start_with?(PREFIX)
      return nil if token.length > MAX_TOKEN_LENGTH

      key = active.find_by(token_digest: Spree::ApiKey.compute_token_digest(token))
      key if key&.usable?
    end

    def usable?
      return false if revoked_at.present?
      return false if expires_at.present? && expires_at <= Time.current
      return false if user.respond_to?(:deactivated?) && user.deactivated?

      user.sellers.exists?(seller_id)
    end

    def revoke!(by:)
      return if revoked_at.present?

      update!(revoked_at: Time.current, revoked_by: by)
    end

    def touch_last_used!
      return if last_used_at.present? && last_used_at > LAST_USED_WRITE_INTERVAL.ago

      update_column(:last_used_at, Time.current)
    end

    def permission_keys
      Spree.permissions.expand_keys(scopes)
    end

    # The plaintext lives only in memory, so a reloaded key never shows it again.
    def reload(*)
      @plaintext_token = nil
      super
    end

    private

    def generate_token
      @plaintext_token = PREFIX + SecureRandom.base58(40)
      self.token_prefix = @plaintext_token[0, 12]
      self.token_digest = Spree::ApiKey.compute_token_digest(@plaintext_token)
    end

    def scopes_are_grantable_to_seller
      unless scopes.is_a?(Array) && scopes.any? && scopes.all? { |scope| scope.is_a?(String) }
        errors.add(:scopes, I18n.t('connect_market.errors.seller_api_key.scopes_not_list'))
        return
      end

      allowed = Spree.permissions.grantable_keys(:seller).map(&:to_s)
      unknown = scopes - allowed
      errors.add(:scopes, I18n.t('connect_market.errors.seller_api_key.unknown_scopes', scopes: unknown.join(', '))) if unknown.any?
    end

    def scopes_unchanged
      errors.add(:scopes, I18n.t('connect_market.errors.seller_api_key.scopes_immutable')) if scopes_changed?
    end

    def user_is_seller_member
      return if user && seller_id && user.sellers.exists?(seller_id)

      errors.add(:user, I18n.t('connect_market.errors.seller_api_key.not_seller_member'))
    end

    def expires_in_future
      return if expires_at.blank? || expires_at.future?

      errors.add(:expires_at, I18n.t('connect_market.errors.seller_api_key.expires_in_past'))
    end
  end
end
