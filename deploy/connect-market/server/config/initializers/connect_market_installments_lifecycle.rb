Spree.hooks.register('carts.complete.validate', 'ConnectMarket::Installments::GuardPlacement')
Spree.hooks.register('orders.complete.validate', 'ConnectMarket::Installments::GuardPlacement')
Spree.hooks.register('orders.cancel.before_cancel', 'ConnectMarket::Installments::GuardCancel')
Spree.hooks.register('refunds.create.validate', 'ConnectMarket::Installments::GuardRefund')
Spree.hooks.register('fulfillments.fulfill.validate', 'ConnectMarket::Installments::GuardDispatch')

# Autoloaded constants are not ready inside an initializer, so the subscriber is
# registered once the app is loaded and before Spree activates its subscribers.
Rails.application.config.after_initialize do
  Spree.subscribers << ConnectMarket::Installments::DispatchSubscriber
end
