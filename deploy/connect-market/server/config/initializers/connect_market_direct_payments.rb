Spree.hooks.register('carts.complete.validate', 'ConnectMarket::PaymentMethods::GuardDirectPlacement')

# Core builds the payment method list in its own after_initialize, so this runs later.
Rails.application.config.after_initialize do
  methods = Rails.application.config.spree.payment_methods
  methods << ConnectMarket::PaymentMethods::DirectToSeller unless methods.any? { |klass| klass.name == ConnectMarket::PaymentMethods::DirectToSeller.name }
end
