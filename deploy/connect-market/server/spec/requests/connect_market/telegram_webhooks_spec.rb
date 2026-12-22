require 'rails_helper'

RSpec.describe 'Telegram webhook for order notices', type: :request do
  let!(:store) { create(:store, default: true) }
  let(:token) { 'bot-test-token-123' }
  let(:secret) { ConnectMarket::OrderNotices.webhook_secret }
  let(:path) { '/api/v3/webhooks/connect/telegram' }
  let(:headers) { { 'CONTENT_TYPE' => 'application/json', 'X-Telegram-Bot-Api-Secret-Token' => secret } }
  let(:chat_model) { ConnectMarket::OrderNotices::Chat }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('CONNECT_TELEGRAM_BOT_TOKEN').and_return(token)
  end

  def message(text, chat: { 'id' => 555, 'type' => 'private' })
    { update_id: 1, message: { message_id: 1, text:, chat: }.compact }.to_json
  end

  def issue_code
    chat_model.issue_link!(store:)
  end

  it 'answers 404 without a token' do
    allow(ENV).to receive(:[]).with('CONNECT_TELEGRAM_BOT_TOKEN').and_return(nil)

    post path, params: message('/start x'), headers: headers

    expect(response).to have_http_status(:not_found)
  end

  it 'answers 401 for a wrong secret' do
    post path, params: message("/start #{issue_code}"), headers: headers.merge('X-Telegram-Bot-Api-Secret-Token' => 'nope')

    expect(response).to have_http_status(:unauthorized)
    expect(chat_model.active.count).to eq(0)
  end

  it 'answers 413 for a body over 64 KB' do
    post path, params: message("/start #{issue_code}" + ('a' * 70_000)), headers: headers

    expect(response).to have_http_status(:content_too_large)
    expect(chat_model.active.count).to eq(0)
  end

  it 'links a private chat with a valid code and queues the confirmation' do
    code = issue_code

    expect { post path, params: message("/start #{code}"), headers: headers }
      .to have_enqueued_job(ConnectMarket::OrderNotices::ConfirmLinkJob)

    expect(response).to have_http_status(:ok)
    expect(chat_model.active.last.chat_id).to eq('555')
  end

  it 'links a group with the /start@bot form' do
    code = issue_code

    post path, params: message("/start@connect_bot #{code}", chat: { 'id' => -100_777, 'title' => 'Shop', 'type' => 'supergroup' }),
               headers: headers

    expect(chat_model.active.last).to have_attributes(chat_id: '-100777', title: 'Shop')
  end

  it 'does not link a code a second time' do
    code = issue_code
    post path, params: message("/start #{code}"), headers: headers

    expect { post path, params: message("/start #{code}"), headers: headers }
      .not_to change(chat_model, :count)
    expect(response).to have_http_status(:ok)
  end

  it 'does not link an expired code' do
    code = issue_code
    chat_model.last.update!(link_expires_at: 1.second.ago)

    post path, params: message("/start #{code}"), headers: headers

    expect(chat_model.active).to be_empty
    expect(response).to have_http_status(:ok)
  end

  it 'does not link a code that was never issued' do
    post path, params: message('/start ' + ('z' * 32)), headers: headers

    expect(chat_model.active).to be_empty
    expect(response).to have_http_status(:ok)
  end

  it 'ignores other messages and answers 200' do
    post path, params: message('hello'), headers: headers

    expect(response).to have_http_status(:ok)
    expect(response.body).to be_empty
  end
end
