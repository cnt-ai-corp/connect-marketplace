namespace :connect_market do
  namespace :installments do
    desc 'Create the installment payment method once, inactive and visible on the storefront'
    task method: :environment do
      store = Spree::Store.default || abort('No default store')
      gateway = ConnectMarket::Installments::Gateway.find_or_initialize_by(store: store)
      if gateway.persisted?
        puts "Already exists: #{gateway.name}"
      else
        gateway.assign_attributes(name: 'Рассрочка', active: false, storefront_visible: true, capture_method: 'manual')
        gateway.save!
        puts "Created: #{gateway.name}"
      end
    end
  end
end
