module ConnectMarket
  module OrderNotices
    class ConfirmLinkJob < ApplicationJob
      queue_as :default

      retry_on TelegramClient::Unavailable, wait: :polynomially_longer, attempts: 5
      discard_on ActiveRecord::RecordNotFound
      discard_on(TelegramClient::Refused) { |_job, error| Rails.error.report(error, handled: true) }
      discard_on(TelegramClient::Misconfigured) { |_job, error| Rails.error.report(error, handled: true) }

      def perform(chat_row_id)
        return unless OrderNotices.enabled?

        chat = Chat.find(chat_row_id)
        TelegramClient.new.send_message(chat_id: chat.chat_id,
                                        text: 'Готово: сюда будут приходить новые заказы Connect Market.')
      end
    end
  end
end
