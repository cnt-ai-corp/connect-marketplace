# Subscribers are registered once the app is loaded, as for installments.
Rails.application.config.after_initialize do
  Spree.subscribers << ConnectMarket::OrderNotices::OrderSubscriber
end
