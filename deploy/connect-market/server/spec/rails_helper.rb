ENV['RAILS_ENV'] = 'test'
require_relative '../config/environment'
require 'rspec/rails'
require 'webmock/rspec'
require 'ffaker'
require 'spree/testing_support/factories'

Dir[File.join(__dir__, 'support/**/*.rb')].each { |file| require file }

WebMock.disable_net_connect!(allow_localhost: true)

RSpec.configure do |config|
  config.include FactoryBot::Syntax::Methods
  config.use_transactional_fixtures = true
  config.infer_spec_type_from_file_location!
  config.filter_rails_from_backtrace!
  # cloudflare-rails fetches Cloudflare's address ranges on the first request.
  config.before { stub_request(:get, %r{\Ahttps://www\.cloudflare\.com/ips-v[46]}).to_return(body: '') }
end
