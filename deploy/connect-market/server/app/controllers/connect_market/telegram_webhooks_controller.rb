module ConnectMarket
  # Telegram sends /start <code> here when someone opens a link from the rake task.
  class TelegramWebhooksController < ActionController::API
    MAX_BODY = 64.kilobytes
    START_CODE = %r{\A/start(?:@\w+)? ([\w-]{20,64})\z}

    def create
      return head :not_found unless ConnectMarket::OrderNotices.enabled?
      return head :unauthorized unless valid_secret?

      body = request.body.read(MAX_BODY + 1).to_s
      return head :content_too_large if body.bytesize > MAX_BODY

      link_from(body)
      head :ok
    end

    private

    def valid_secret?
      ActiveSupport::SecurityUtils.secure_compare(request.headers['X-Telegram-Bot-Api-Secret-Token'].to_s,
                                                  ConnectMarket::OrderNotices.webhook_secret)
    end

    def link_from(body)
      message = JSON.parse(body)['message']
      return unless message.is_a?(Hash)

      code = START_CODE.match(message['text'].to_s)&.[](1)
      return if code.nil?

      chat_id = message.dig('chat', 'id')
      return if chat_id.nil?

      chat = ConnectMarket::OrderNotices::Chat.link!(code:, chat_id:, title: message.dig('chat', 'title'))
      ConnectMarket::OrderNotices::ConfirmLinkJob.perform_later(chat.id) if chat
    rescue JSON::ParserError
      nil
    end
  end
end
