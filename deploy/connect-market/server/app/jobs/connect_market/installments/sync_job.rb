module ConnectMarket
  module Installments
    # Carries one contract's state to the marketplace after a gateway event.
    # The webhook is answered at once, so a gateway outage is retried here.
    class SyncJob < ApplicationJob
      queue_as :default

      retry_on Client::Unavailable, wait: :polynomially_longer, attempts: 5
      discard_on ActiveRecord::RecordNotFound

      def perform(payment_session_id)
        session = Spree::PaymentSession.find(payment_session_id)
        Spree::Current.store = session.store
        Sync.call(session)
      end
    end
  end
end
