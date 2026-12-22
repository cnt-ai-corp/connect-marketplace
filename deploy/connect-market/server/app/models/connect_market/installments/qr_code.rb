module ConnectMarket
  module Installments
    # The QR link and the "waiting for the buyer" flag come from the gateway
    # and are stored with the session only while the feature is switched on.
    # The buyer signs on their own device, so nothing here confirms anything.
    module QrCode
      KEYS = %w[qr_url awaiting_customer].freeze
      OPEN_STATES = %w[open signed].freeze

      def self.enabled? = ENV['CONNECT_INSTALLMENTS_QR'] == '1'

      def self.apply(external_data, remote)
        data = external_data.to_h.except(*KEYS)
        return data unless enabled?

        data['qr_url'] = remote.qr_url if remote.qr_url.present? && OPEN_STATES.include?(remote.state)
        data['awaiting_customer'] = true if remote.awaiting_customer
        data
      end
    end
  end
end
