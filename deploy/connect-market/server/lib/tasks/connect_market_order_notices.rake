namespace :connect_market do
  namespace :order_notices do
    desc 'Point the Telegram bot at this app and print the links that attach a chat'
    task link: :environment do
      abort 'CONNECT_TELEGRAM_BOT_TOKEN is not set' unless ConnectMarket::OrderNotices.enabled?

      store = Spree::Store.default || abort('No default store')
      client = ConnectMarket::OrderNotices::TelegramClient.new
      username = client.get_me['username']
      client.set_webhook(url: "https://#{ENV.fetch('SPREE_HOST')}/api/v3/webhooks/connect/telegram",
                         secret_token: ConnectMarket::OrderNotices.webhook_secret)
      code = ConnectMarket::OrderNotices::Chat.issue_link!(store:)

      puts "Личный чат: https://t.me/#{username}?start=#{code}"
      puts "Группа: https://t.me/#{username}?startgroup=#{code}"
      puts 'Ссылки действуют 24 часа.'
    end
  end
end
