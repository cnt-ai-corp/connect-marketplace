# The gateway adapter is set only when all three settings are present. Without
# them, installments are not configured and every purchase skips them.
Rails.application.config.to_prepare do
  ConnectMarket::Installments::Client.adapter = ConnectMarket::Installments::HttpClient.from_env
end
