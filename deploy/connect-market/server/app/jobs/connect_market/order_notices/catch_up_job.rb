module ConnectMarket
  module OrderNotices
    # Covers orders whose order.placed event was lost. Only orders finished
    # after the chat was linked, and at least two minutes ago, are picked up.
    class CatchUpJob < ApplicationJob
      queue_as :default

      LIMIT = 50

      def perform
        return unless OrderNotices.enabled?

        Chat.active.find_each do |chat|
          since = [chat.linked_at, Chat::LINK_TTL.ago].max
          orders = Spree::Order.where(store_id: chat.store_id, completed_at: since..2.minutes.ago)
                               .where.not(status: 'canceled')
                               .where.not(id: Notice.where(chat:).where.not(sent_at: nil).or(Notice.where(chat:).where.not(failed_at: nil)).select(:order_id))
                               .order(:completed_at).limit(LIMIT)
          orders.each { |order| DeliverJob.perform_later(order.id, chat.id) }
        end
      end
    end
  end
end
