Rails.application.config.to_prepare do
  # Store::ResourceController does not inherit from Store::BaseController, so both need the module.
  [Spree::Api::V3::Store::BaseController, Spree::Api::V3::Store::ResourceController].each do |klass|
    klass.prepend(ConnectMarket::StoreBuyerTokenAuthentication) unless klass.ancestors.include?(ConnectMarket::StoreBuyerTokenAuthentication)
  end
end
