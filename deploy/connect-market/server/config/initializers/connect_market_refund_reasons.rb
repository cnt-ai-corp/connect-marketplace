# Core seeds these refund reasons under English names. A Russian store gets
# the Russian name instead, and an English reason it already has is reused.
module ConnectMarket
  module RussianRefundReasons
    NAMES = {
      'Return processing' => 'Обработка возврата',
      'Order Canceled' => 'Заказ отменён',
      'Shipment Canceled' => 'Отправление отменено'
    }.freeze

    def return_processing_reason(store = Spree::Current.store)
      localized_reason(store, Spree::RefundReason::RETURN_PROCESSING_REASON) { super(store) }
    end

    def order_canceled_reason(store = Spree::Current.store)
      localized_reason(store, Spree::RefundReason::ORDER_CANCELED_REASON) { super(store) }
    end

    def shipment_canceled_reason(store = Spree::Current.store)
      localized_reason(store, Spree::RefundReason::SHIPMENT_CANCELED_REASON) { super(store) }
    end

    private

    def localized_reason(store, english_name)
      scope = where(store: store)
      russian_name = NAMES.fetch(english_name)

      existing = scope.find_by(name: russian_name) || scope.find_by(name: english_name)
      return existing if existing
      return scope.create!(name: russian_name) if store&.default_locale.to_s == 'ru'

      yield
    end
  end
end

Rails.application.config.to_prepare do
  refund_reason = Spree::RefundReason.singleton_class
  next if refund_reason.ancestors.include?(ConnectMarket::RussianRefundReasons)

  refund_reason.prepend(ConnectMarket::RussianRefundReasons)
end
