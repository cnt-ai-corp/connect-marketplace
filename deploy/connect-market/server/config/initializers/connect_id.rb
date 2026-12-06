# Connect ID (Zitadel) sign-in for the admin dashboard.
#
# Registered only when the client is configured, so the app still boots
# without it. Admin accounts are never created by a sign-in: a Connect ID
# login links to an existing admin with the same verified email.
#
# CONNECT_ID_PASSWORD_LOGIN=false hides the email + password form, leaving
# Connect ID as the only way in.
Rails.application.config.after_initialize do
  if ENV['CONNECT_ID_CLIENT_ID'].present? && ENV['CONNECT_ID_CLIENT_SECRET'].present?
    host = ENV.fetch('SPREE_HOST')

    Spree.admin_authentication_strategies.add(
      :zitadel,
      Spree::Authentication::Strategies::OidcStrategy.configure(
        issuer: ENV.fetch('CONNECT_ID_ISSUER', 'https://login.cnt.me'),
        client_id: ENV['CONNECT_ID_CLIENT_ID'],
        client_secret: ENV['CONNECT_ID_CLIENT_SECRET'],
        redirect_uri: "https://#{host}/api/v3/admin/auth/callback/zitadel",
        label: 'Connect ID'
      )
    )

    Spree.admin_authentication_strategies.remove(:email) if ENV['CONNECT_ID_PASSWORD_LOGIN'] == 'false'
  end
end
