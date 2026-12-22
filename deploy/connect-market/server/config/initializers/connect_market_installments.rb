# Core builds the payment method list in its own after_initialize, so this runs later.
Rails.application.config.after_initialize do
  methods = Rails.application.config.spree.payment_methods
  methods << ConnectMarket::Installments::Gateway unless methods.any? { |klass| klass.name == ConnectMarket::Installments::Gateway.name }
end
