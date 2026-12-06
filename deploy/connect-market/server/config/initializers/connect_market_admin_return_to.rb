Rails.application.config.to_prepare do
  if defined?(Spree::Api::V3::Oauth::AuthorizationsController)
    mod = ConnectMarket::AdminReturnTo::AuthorizeRemembersConsent
    unless Spree::Api::V3::Oauth::AuthorizationsController.ancestors.include?(mod)
      Spree::Api::V3::Oauth::AuthorizationsController.prepend(mod)
    end
  end

  if defined?(Spree::Api::V3::Admin::AuthController)
    mod = ConnectMarket::AdminReturnTo::CallbackReturnsToConsent
    unless Spree::Api::V3::Admin::AuthController.ancestors.include?(mod)
      Spree::Api::V3::Admin::AuthController.prepend(mod)
    end
  end
end
