namespace :connect_market do
  desc 'Register the staff and buyer MCP OAuth clients on the default store (idempotent)'
  task mcp_clients: :environment do
    store = Spree::Store.default
    abort 'No default store to register clients on' if store.nil?

    claude_uris = [
      'https://claude.ai/api/mcp/auth_callback',
      'http://127.0.0.1/callback',
      'http://localhost:3118/callback'
    ]
    chatgpt_uris = [
      'https://chatgpt.com/connector_platform_oauth_redirect',
      'http://127.0.0.1/callback'
    ]
    # Cursor has used a custom scheme, a loopback port and a cursor.com callback,
    # depending on version; register all three (forum.cursor.com threads 165019, 171867).
    cursor_uris = [
      'cursor://anysphere.cursor-mcp/oauth/callback',
      'http://localhost:8787/callback',
      'https://www.cursor.com/agents/mcp/oauth/callback'
    ]

    staff = {
      'Claude (staff)' => claude_uris,
      'ChatGPT (staff)' => chatgpt_uris,
      'Cursor (staff)' => cursor_uris
    }
    buyers = {
      'Claude (buyers)' => claude_uris,
      'ChatGPT (buyers)' => chatgpt_uris,
      'Cursor (buyers)' => cursor_uris
    }

    applications = (staff.merge(buyers)).map do |name, uris|
      application = Spree::OauthApplication.find_or_initialize_by(store: store, name: name)
      application.confidential = false
      application.redirect_uri = uris.join("\n")
      application.save! if application.new_record? || application.changed?
      [name, application]
    end.to_h

    applications.each_value { |application| puts "#{application.name}\t#{application.uid}" }
    buyer_uids = buyers.keys.map { |name| applications.fetch(name).uid }
    puts "CONNECT_BUYER_OAUTH_CLIENT_IDS=#{buyer_uids.join(',')}"
  end
end
