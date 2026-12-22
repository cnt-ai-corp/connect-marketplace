module ConnectMarket
  module OrderNotices
    # Sends one order notice to one chat. Both are looked up again here, so a
    # job that runs late sees the current state of the order and the chat.
    class DeliverJob < ApplicationJob
      queue_as :default

      retry_on TelegramClient::Unavailable, wait: :polynomially_longer, attempts: 5
      discard_on ActiveRecord::RecordNotFound
      # The notice stays unsent on purpose: CatchUpJob queues it again once the token is fixed.
      discard_on(TelegramClient::Misconfigured) { |_job, error| Rails.error.report(error, handled: true) }

      def perform(order_id, chat_row_id)
        return unless OrderNotices.enabled?

        order = Spree::Order.find(order_id)
        chat = Chat.find(chat_row_id)
        return unless chat.active? && order.completed_at && !order.canceled?

        notice = find_notice(order, chat)
        notice.with_lock do
          return if notice.sent_at || notice.failed_at

          deliver(notice, order, chat)
        end
      end

      private

      def find_notice(order, chat)
        Notice.find_or_create_by!(order:, chat:)
      rescue ActiveRecord::RecordNotUnique
        Notice.find_by!(order:, chat:)
      end

      def deliver(notice, order, chat)
        send_to(chat, message_text(order))
        notice.update!(sent_at: Time.current)
      rescue TelegramClient::Refused => e
        notice.update!(failed_at: Time.current)
        chat.update!(revoked_at: Time.current) if e.code == 403
        Rails.error.report(e, handled: true)
      end

      # Telegram moved the group to a new id: keep the new one and send once more.
      def send_to(chat, text)
        client = TelegramClient.new
        client.send_message(chat_id: chat.chat_id, text:)
      rescue TelegramClient::Refused => e
        raise if e.migrate_to_chat_id.blank?

        chat.update!(chat_id: e.migrate_to_chat_id.to_s)
        client.send_message(chat_id: chat.chat_id, text:)
      end

      def message_text(order)
        shop = order.seller&.name || order.store.name
        <<~TEXT.chomp
          Новый заказ #{order.number}
          Сумма: #{order.display_total}
          Магазин: #{shop}
          https://#{ENV['SPREE_HOST']}/dashboard/#{order.store.prefixed_id}/orders/#{order.prefixed_id}
        TEXT
      end
    end
  end
end
