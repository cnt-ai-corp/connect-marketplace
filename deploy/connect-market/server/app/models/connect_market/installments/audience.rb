module ConnectMarket
  module Installments
    # Who may see installments: nobody, only test buyers, or everybody.
    class Audience
      MODES = %w[off test live].freeze

      # Anything other than a known mode means off.
      class_attribute :mode, default: ENV.fetch('CONNECT_INSTALLMENTS_MODE', nil)
      class_attribute :test_customers,
                      default: ENV.fetch('CONNECT_INSTALLMENTS_TEST_CUSTOMERS', '').split(',').map(&:strip).compact_blank

      def self.open_to?(purchase)
        case current_mode
        when 'live' then true
        when 'test' then test_buyer?(purchase)
        else false
        end
      end

      # The code is read on each call and never logged. Short codes are refused.
      def self.preview_code?(code)
        return false unless current_mode == 'test'

        expected = ENV.fetch('CONNECT_INSTALLMENTS_TEST_CODE', '')
        expected.length >= 20 && ActiveSupport::SecurityUtils.secure_compare(code.to_s, expected)
      end

      def self.current_mode
        MODES.include?(mode) ? mode : 'off'
      end

      # Order metadata is not read: a buyer can send it.
      def self.test_buyer?(purchase)
        return true if test_customers.include?(purchase.customer&.prefixed_id)

        purchase.is_a?(Spree::Order) && SiteRequest.exists?(order_id: purchase.id, test_buyer: true)
      end
      private_class_method :test_buyer?
    end
  end
end
