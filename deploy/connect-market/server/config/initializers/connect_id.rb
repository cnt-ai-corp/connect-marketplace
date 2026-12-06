# Connect ID (Zitadel) sign-in for staff, sellers and customers.
# Design: docs/plans/connect-market-connect-id-sign-in.md
#
# One client, one registry key ("zitadel") everywhere, and a fixed callback per
# surface. Registered only when the client is configured, so the app still
# boots without it.
#
# - Staff use upstream's redirect flow (/api/v3/admin/auth/callback/zitadel).
# - Sellers use ConnectId::SellerSessionsController, which exchanges the code
#   through the seller registry.
# - Customers sign in on the storefront, which posts the code to
#   /api/v3/store/auth/login. Only customers are created on first sign-in.
#
# CONNECT_ID_PASSWORD_LOGIN=false removes the email + password strategy from
# every surface, leaving Connect ID as the only way in (see config/routes.rb
# for the registration and password-reset routes it closes).
Rails.application.config.after_initialize do
  ActionMailer::Base.register_interceptor(ConnectId::SyntheticEmail)

  next unless ENV['CONNECT_ID_CLIENT_ID'].present? && ENV['CONNECT_ID_CLIENT_SECRET'].present?

  origin = "https://#{ENV.fetch('SPREE_HOST')}"
  client = {
    issuer: ENV.fetch('CONNECT_ID_ISSUER', 'https://login.cnt.me'),
    client_id: ENV['CONNECT_ID_CLIENT_ID'],
    client_secret: ENV['CONNECT_ID_CLIENT_SECRET'],
    label: 'Connect ID'
  }

  Spree.admin_authentication_strategies.add(
    :zitadel,
    Spree::Authentication::Strategies::OidcStrategy.configure(
      **client, redirect_uri: "#{origin}/api/v3/admin/auth/callback/zitadel"
    )
  )
  Spree.seller_authentication_strategies.add(
    :zitadel,
    ConnectId::CodeExchangeStrategy.configure(
      **client, redirect_uri: "#{origin}/api/v3/seller/auth/connect_id/callback",
      start_url: "#{origin}/api/v3/seller/auth/connect_id/start"
    )
  )
  Spree.store_authentication_strategies.add(
    :zitadel,
    ConnectId::CodeExchangeStrategy.configure(
      **client, redirect_uri: "#{origin}/auth/connect-id/callback",
      start_url: "#{origin}/auth/connect-id/start", provision: true
    )
  )

  if ENV['CONNECT_ID_PASSWORD_LOGIN'] == 'false'
    Spree.admin_authentication_strategies.remove(:email)
    Spree.seller_authentication_strategies.remove(:email)
    Spree.store_authentication_strategies.remove(:email)
  end
end
