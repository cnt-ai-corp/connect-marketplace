module ConnectMarket
  module PaymentMethods
    # A basket can gain a second seller or store balance after the buyer chose
    # pay-the-seller. Then the buyer would pay one seller for goods another one
    # sells, so the placement is refused before any money moves.
    class GuardDirectPlacement
      def call(workflow)
        cart = workflow.cart
        return unless cart.payments.valid.any? { |payment| payment.payment_method.is_a?(DirectToSeller) }
        return if ConnectMarket::SingleSeller.for(cart)

        workflow.errors.add(:base, :direct_payment_several_sellers, message: I18n.t('connect_market.errors.direct_payments.several_sellers'))
        workflow.reject!
      end
    end
  end
end
