module ConnectId
  # Connect ID does not require an email: some people sign in with a phone
  # only, and some have no email at all. Spree requires one on every account,
  # so those people get an address nobody can receive mail at. Everything
  # else works for them; mail to such an address is simply not sent.
  module SyntheticEmail
    # Zitadel's own placeholder for phone-only users, and ours for the rest.
    DOMAINS = %w[phone.id.cnt.me no-email.id.cnt.me].freeze

    # Connect ID's shared test accounts (fixed one-time codes, no real
    # messages): the .test domain and the +7 999 000 010x numbers.
    TEST_ACCOUNT = /\A(?:[^@]+@(?:[a-z0-9-]+\.)*test|7999000010\d@phone\.id\.cnt\.me)\z/i

    def self.test_account?(address)
      TEST_ACCOUNT.match?(address.to_s)
    end

    def self.for(sub)
      "#{sub.to_s.parameterize}@no-email.id.cnt.me"
    end

    def self.synthetic?(address)
      DOMAINS.include?(address.to_s.split('@').last.to_s.downcase)
    end

    # ActionMailer interceptor: drops synthetic recipients, and the message
    # when none are left.
    def self.delivering_email(message)
      message.to = Array(message.to).reject { |address| synthetic?(address) }
      message.perform_deliveries = false if message.to.blank?
    end
  end
end
