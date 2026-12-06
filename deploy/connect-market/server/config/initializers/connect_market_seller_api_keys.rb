Rails.application.config.to_prepare do
  [Spree::Api::V3::Seller::BaseController, Spree::Api::V3::Seller::ResourceController].each do |klass|
    klass.prepend(ConnectMarket::SellerApiKeyAuthentication) unless klass.ancestors.include?(ConnectMarket::SellerApiKeyAuthentication)
  end
end
