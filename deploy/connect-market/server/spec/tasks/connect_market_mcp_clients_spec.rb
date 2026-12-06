require 'rails_helper'

RSpec.describe 'connect_market:mcp_clients' do
  let!(:store) { create(:store, default: true) }
  let(:task_name) { 'connect_market:mcp_clients' }

  before do
    Rails.application.load_tasks unless Rake::Task.task_defined?(task_name)
  end

  def run_task
    Rake::Task[task_name].reenable
    original = $stdout
    $stdout = StringIO.new
    Rake::Task[task_name].invoke
    $stdout.string
  ensure
    $stdout = original
  end

  it 'creates six applications and prints their ids and the buyer allow-list' do
    output = run_task

    expect(Spree::OauthApplication.where(store: store).count).to eq(6)
    buyer_uids = Spree::OauthApplication.where(store: store, name: ['Claude (buyers)', 'ChatGPT (buyers)', 'Cursor (buyers)'])
                                        .map(&:uid)
    expect(output).to include("Claude (staff)\t")
    buyer_line = output.lines.find { |line| line.start_with?('CONNECT_BUYER_OAUTH_CLIENT_IDS=') }
    expect(buyer_line.delete_prefix('CONNECT_BUYER_OAUTH_CLIENT_IDS=').strip.split(',')).to match_array(buyer_uids)
  end

  it 'creates no more applications when run twice' do
    run_task
    run_task

    expect(Spree::OauthApplication.where(store: store).count).to eq(6)
  end

  it 'restores a redirect URI that was changed' do
    run_task
    application = Spree::OauthApplication.find_by!(store: store, name: 'Claude (staff)')
    expected = application.redirect_uri
    application.update!(redirect_uri: 'https://example.invalid/old')

    run_task

    expect(application.reload.redirect_uri).to eq(expected)
    expect(application.redirect_uri.split("\n")).to include('https://claude.ai/api/mcp/auth_callback')
  end

  it 'never prints a client secret' do
    output = run_task

    Spree::OauthApplication.where(store: store).pluck(:secret).compact.each do |secret|
      expect(output).not_to include(secret)
    end
  end
end
