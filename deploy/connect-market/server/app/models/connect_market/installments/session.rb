module ConnectMarket
  module Installments
    # The buyer's payment for one installment contract. The gateway's state
    # reaches it only through ConnectMarket::Installments::Sync.
    class Session < Spree::PaymentSession
      has_one :installment_operation, class_name: 'ConnectMarket::Installments::Operation',
                                      foreign_key: :payment_session_id
    end
  end
end
