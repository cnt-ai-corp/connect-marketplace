namespace :connect_market do
  namespace :direct_payment do
    desc 'Add the pay-the-seller payment method to the default store, once'
    task enable: :environment do
      store = Spree::Store.default
      abort 'No default store' if store.nil?

      method = store.payment_methods.find_or_initialize_by(type: ConnectMarket::PaymentMethods::DirectToSeller.name)
      if method.new_record?
        method.update!(
          name: 'По договорённости с продавцом',
          description: 'Продавец свяжется с вами и согласует оплату и доставку.',
          active: true,
          storefront_visible: true,
          capture_method: 'manual'
        )
      end

      puts "Direct payment method #{method.prefixed_id}"
    end
  end
end
