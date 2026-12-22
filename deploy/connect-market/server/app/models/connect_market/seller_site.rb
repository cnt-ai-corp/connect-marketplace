module ConnectMarket
  # A seller's own website. It is a sales channel of its own, and its
  # publishable key is bound to that channel, so the server decides what the
  # site can read.
  class SellerSite < ApplicationRecord
    include Spree::PrefixedId
    has_prefix_id :csite

    self.table_name = 'connect_seller_sites'

    SETTINGS = %w[title description hero_title hero_text announcement whatsapp telegram instagram address working_hours].freeze
    MAX_SETTING_LENGTH = 500
    SLUG_FORMAT = /\A[a-z0-9-]{1,60}\z/
    WHATSAPP_FORMAT = /\A\d{10,15}\z/
    # A telegram value is a phone number with +, or a username.
    TELEGRAM_FORMAT = /\A(\+\d{10,15}|[A-Za-z][A-Za-z0-9_]{4,31})\z/
    TEMPORARY_DOMAIN_FORMAT = /\A[a-z0-9-]+(\.[a-z0-9-]+)+\z/

    belongs_to :seller, class_name: 'Spree::Seller'
    belongs_to :channel, class_name: 'Spree::Channel'
    belongs_to :root_category, class_name: 'Spree::Category'
    has_many :site_orders, class_name: 'ConnectMarket::SiteOrder', dependent: :restrict_with_exception

    scope :active, -> { where(active: true) }

    normalizes :temporary_domain, with: ->(value) { value.presence }

    validates :domain, presence: true, uniqueness: true
    validates :temporary_domain, format: { with: TEMPORARY_DOMAIN_FORMAT }, uniqueness: true, allow_nil: true
    validate :settings_are_valid

    def self.for_seller(seller)
      active.find_by(seller: seller)
    end

    def self.for_channel(channel)
      active.find_by(channel: channel)
    end

    def sections
      root_category.children.order(:lft)
    end

    # The site is served on the temporary address until the main domain points at it.
    def url
      "https://#{temporary_domain || domain}"
    end

    def urls
      [temporary_domain, domain].compact.uniq.map { |host| "https://#{host}" }
    end

    def url_for(product)
      "#{url}/product/#{product.slug}"
    end

    def section_payload(section)
      slug = section.permalink.split('/').last

      {
        id: section.prefixed_id,
        name: section.name,
        slug: slug,
        description: section.description,
        meta_title: section.meta_title,
        meta_description: section.meta_description,
        products_count: section.products_count,
        url: "#{url}/catalog/#{slug}"
      }
    end

    private

    def settings_are_valid
      settings.each do |key, value|
        unless SETTINGS.include?(key)
          errors.add(:settings, I18n.t('connect_market.errors.seller_sites.unknown_setting', key: key))
          next
        end

        unless value.is_a?(String)
          errors.add(:settings, I18n.t('connect_market.errors.seller_sites.setting_not_text', key: key))
          next
        end

        if value.length > MAX_SETTING_LENGTH
          errors.add(:settings, I18n.t('connect_market.errors.seller_sites.setting_too_long', key: key, count: MAX_SETTING_LENGTH))
        end

        case key
        when 'whatsapp'
          errors.add(:settings, I18n.t('connect_market.errors.seller_sites.whatsapp_format')) unless value.match?(WHATSAPP_FORMAT)
        when 'telegram'
          errors.add(:settings, I18n.t('connect_market.errors.seller_sites.telegram_format')) unless value.match?(TELEGRAM_FORMAT)
        end
      end
    end
  end
end
