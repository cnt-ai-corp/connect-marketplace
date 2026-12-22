module ConnectMarket
  module Installments
    # The first payment the buyer makes to the seller directly, before the order
    # exists. The gateway sets every amount and date; this module only copies them.
    module DownPayment
      def self.attributes_for(remote)
        down = remote.down_payment
        return { down_payment_minor: nil, down_payment_state: nil, down_payment_expires_at: nil,
                 down_payment_claimed_at: nil, down_payment_seller_url: nil } if down.nil?

        { down_payment_minor: down.amount_minor, down_payment_state: down.state,
          down_payment_expires_at: down.expires_at, down_payment_claimed_at: down.claimed_at,
          down_payment_seller_url: down.seller_url }
      end

      def self.apply(external_data, remote)
        data = external_data.to_h.except('down_payment')
        down = remote.down_payment
        if remote.state == 'signed' && Operation::WAITING_DOWN_PAYMENT_STATES.include?(down&.state)
          data['down_payment'] = payload(amount_minor: down.amount_minor, state: down.state,
                                         expires_at: down.expires_at, claimed_at: down.claimed_at)
        end
        data
      end

      def self.payload(amount_minor:, state:, expires_at:, claimed_at:)
        { 'amount' => amount_minor, 'state' => state, 'expires_at' => expires_at&.iso8601, 'claimed_at' => claimed_at&.iso8601 }
      end
    end
  end
end
