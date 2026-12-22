require 'rails_helper'

RSpec.describe ConnectMarket::OrderNotices::DeliverJob, type: :job do
  let!(:store) { create(:store, default: true) }
  let!(:market) { create(:market, store:, currency: 'RUB') }
  let(:token) { 'bot-test-token-123' }
  let(:url) { "https://api.telegram.org/bot#{token}/sendMessage" }
  let(:order) { create(:order, store:, currency: 'RUB', completed_at: 10.minutes.ago) }
  let(:chat) do
    ConnectMarket::OrderNotices::Chat.create!(store:, chat_id: '-100200', title: 'Orders', linked_at: 1.hour.ago)
  end
  let(:ok) { { status: 200, body: { ok: true, result: {} }.to_json } }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('CONNECT_TELEGRAM_BOT_TOKEN').and_return(token)
  end

  def deliver
    described_class.perform_now(order.id, chat.id)
  end

  it 'sends one message with the number, total, shop and link, and no buyer data' do
    stub_request(:post, url).to_return(ok)

    deliver

    expect(WebMock).to have_requested(:post, url).with { |request|
      text = JSON.parse(request.body)['text']
      buyer = [order.email, order.bill_address&.firstname, order.bill_address&.lastname, order.bill_address&.phone]
      text.include?("Новый заказ #{order.number}") && text.include?('Сумма:') && text.include?('Магазин:') &&
        text.include?("/dashboard/#{store.prefixed_id}/orders/#{order.prefixed_id}") &&
        buyer.compact_blank.none? { |value| text.include?(value) }
    }.once
  end

  it 'sends once when the job runs twice' do
    stub_request(:post, url).to_return(ok)

    deliver
    deliver

    expect(a_request(:post, url)).to have_been_made.once
    expect(ConnectMarket::OrderNotices::Notice.last.sent_at).to be_present
  end

  it 'retries a server error and sends on the next attempt' do
    stub_request(:post, url).to_return({ status: 500, body: '{}' }, ok)

    expect { deliver }.to have_enqueued_job(described_class)
    deliver

    expect(ConnectMarket::OrderNotices::Notice.last.sent_at).to be_present
  end

  it 'retries too many requests' do
    stub_request(:post, url).to_return({ status: 429, body: '{"ok":false,"error_code":429}' }, ok)

    expect { deliver }.to have_enqueued_job(described_class)
    deliver

    expect(ConnectMarket::OrderNotices::Notice.last.sent_at).to be_present
  end

  it 'marks a forbidden chat as failed and revoked, with no retry' do
    stub_request(:post, url).to_return(status: 403, body: '{"ok":false,"error_code":403}')

    expect { deliver }.not_to have_enqueued_job(described_class)

    expect(ConnectMarket::OrderNotices::Notice.last.failed_at).to be_present
    expect(chat.reload.revoked_at).to be_present
  end

  it 'saves a new group id from migrate_to_chat_id and sends once more' do
    stub_request(:post, url).to_return(
      { status: 400, body: { ok: false, error_code: 400, parameters: { migrate_to_chat_id: -100_999 } }.to_json },
      ok
    )

    deliver

    expect(chat.reload.chat_id).to eq('-100999')
    expect(ConnectMarket::OrderNotices::Notice.last.sent_at).to be_present
    expect(WebMock).to have_requested(:post, url).with { |request| JSON.parse(request.body)['chat_id'] == '-100999' }
  end

  it 'does nothing and makes no request without a token' do
    allow(ENV).to receive(:[]).with('CONNECT_TELEGRAM_BOT_TOKEN').and_return(nil)

    deliver

    expect(a_request(:any, /api\.telegram\.org/)).not_to have_been_made
  end

  it 'does not send to a chat that was revoked' do
    chat.update!(revoked_at: Time.current)

    deliver

    expect(a_request(:any, /api\.telegram\.org/)).not_to have_been_made
  end

  it 'does not send for a cancelled order' do
    order.update_column(:status, 'canceled')

    deliver

    expect(a_request(:any, /api\.telegram\.org/)).not_to have_been_made
  end

  it 'leaves the notice unsent on a bad token, and CatchUpJob sends it once the token works' do
    stub_request(:post, url).to_return({ status: 401, body: '{"ok":false,"error_code":401}' }, ok)
    expect(Rails.error).to receive(:report).with(instance_of(ConnectMarket::OrderNotices::TelegramClient::Misconfigured),
                                                 handled: true)

    expect { deliver }.not_to raise_error

    notice = ConnectMarket::OrderNotices::Notice.last
    expect(notice.sent_at).to be_nil
    expect(notice.failed_at).to be_nil
    expect(chat.reload.revoked_at).to be_nil

    perform_enqueued_jobs { ConnectMarket::OrderNotices::CatchUpJob.perform_now }

    expect(notice.reload.sent_at).to be_present
    expect(a_request(:post, url)).to have_been_made.twice
  end
end

RSpec.describe ConnectMarket::OrderNotices::ConfirmLinkJob, type: :job do
  let!(:store) { create(:store, default: true) }
  let(:token) { 'bot-test-token-123' }
  let(:url) { "https://api.telegram.org/bot#{token}/sendMessage" }
  let(:chat) do
    ConnectMarket::OrderNotices::Chat.create!(store:, chat_id: '-100200', title: 'Orders', linked_at: 1.hour.ago)
  end

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('CONNECT_TELEGRAM_BOT_TOKEN').and_return(token)
  end

  it 'does not raise when Telegram forbids the chat' do
    stub_request(:post, url).to_return(status: 403, body: '{"ok":false,"error_code":403}')
    expect(Rails.error).to receive(:report).with(instance_of(ConnectMarket::OrderNotices::TelegramClient::Refused),
                                                 handled: true)

    expect { described_class.perform_now(chat.id) }.not_to raise_error
  end

  it 'does not raise on a bad bot token' do
    stub_request(:post, url).to_return(status: 401, body: '{"ok":false,"error_code":401}')

    expect { described_class.perform_now(chat.id) }.not_to raise_error
  end
end
