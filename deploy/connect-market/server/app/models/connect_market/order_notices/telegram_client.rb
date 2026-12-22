require 'net/http'

module ConnectMarket
  module OrderNotices
    # Calls the Telegram Bot API. The token sits in the request path, so no error
    # raised here carries the request, its URI or an underlying cause.
    class TelegramClient
      class Unavailable < StandardError; end
      class Misconfigured < StandardError; end

      class Refused < StandardError
        attr_reader :code, :migrate_to_chat_id

        def initialize(code:, migrate_to_chat_id: nil)
          @code = code
          @migrate_to_chat_id = migrate_to_chat_id
          super("Telegram refused the request (#{code})")
        end
      end

      API = 'https://api.telegram.org'.freeze
      NETWORK_ERRORS = [Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError,
                        Net::ProtocolError].freeze

      def initialize(token: OrderNotices.bot_token)
        @token = token
      end

      def get_me
        call('getMe')
      end

      def set_webhook(url:, secret_token:)
        call('setWebhook', url:, secret_token:, allowed_updates: ['message'])
      end

      def send_message(chat_id:, text:)
        call('sendMessage', chat_id:, text:, link_preview_options: { is_disabled: true })
      end

      private

      def call(method, payload = {})
        response = post(method, payload)
        body = parse(response.body)
        code = body['error_code'] || response.code.to_i
        return body['result'] if response.is_a?(Net::HTTPSuccess) && body['ok']
        raise Unavailable, 'Telegram is unavailable' if code == 429 || code >= 500
        raise Misconfigured, 'Telegram does not accept the bot token' if [401, 404].include?(code)

        migrate = body.dig('parameters', 'migrate_to_chat_id')
        raise Refused.new(code:, migrate_to_chat_id: migrate)
      end

      def post(method, payload)
        uri = URI("#{API}/bot#{@token}/#{method}")
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = true
        http.open_timeout = 5
        http.read_timeout = 10
        request = Net::HTTP::Post.new(uri.request_uri, 'Content-Type' => 'application/json')
        request.body = payload.to_json
        http.request(request)
      rescue *NETWORK_ERRORS
        raise Unavailable, 'Telegram is unavailable', cause: nil
      end

      def parse(raw)
        JSON.parse(raw.to_s)
      rescue JSON::ParserError
        {}
      end
    end
  end
end
