module ConnectId
  # Staff sign-in through Connect ID, with the same phone-address linking rule
  # as the seller and customer strategy.
  class StaffStrategy < Spree::Authentication::Strategies::OidcStrategy
    prepend PhoneAddressLinking

    class Factory < Spree::Authentication::Strategies::OidcStrategy::Factory
      def build(params:, request_env:, user_class: nil)
        StaffStrategy.new(params: params, request_env: request_env, user_class: user_class, config: config)
      end
    end

    def self.configure(**options)
      Factory.new(super(**options).config)
    end
  end
end
