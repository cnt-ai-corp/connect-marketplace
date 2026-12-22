module ConnectMarket
  module OrderNotices
    class << self
      def bot_token
        ENV['CONNECT_TELEGRAM_BOT_TOKEN'].presence
      end

      def enabled?
        bot_token.present?
      end

      def webhook_secret
        OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, 'telegram-webhook')
      end
    end
  end
end
