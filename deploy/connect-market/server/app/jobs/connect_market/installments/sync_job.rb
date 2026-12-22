module ConnectMarket
  module Installments
    # Carries one contract's state to the marketplace after a gateway event.
    # The webhook is answered at once, so a gateway outage is retried here.
    class SyncJob < ApplicationJob
      queue_as :default

      # ReconcileJob asks again every minute, so an outage leaves no failed job.
      retry_on Client::Unavailable, wait: :polynomially_longer, attempts: 5 do |_job, _error|
      end
      discard_on ActiveRecord::RecordNotFound

      def perform(payment_session_id)
        session = Spree::PaymentSession.find(payment_session_id)
        Spree::Current.store = session.store
        Sync.call(session)
      rescue Client::Refused
        session.installment_operation&.gateway_refused!(source: 'connect_market.installments.sync')
      end
    end
  end
end
