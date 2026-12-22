require 'rails_helper'

RSpec.describe ConnectMarket::OrderNotices::CatchUpJob, type: :job do
  let!(:store) { create(:store, default: true) }
  let(:chat) do
    ConnectMarket::OrderNotices::Chat.create!(store:, chat_id: '-100200', title: 'Orders', linked_at: 1.hour.ago)
  end

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('CONNECT_TELEGRAM_BOT_TOKEN').and_return('bot-test-token-123')
  end

  it 'picks up a missed order and skips the ones that do not belong' do
    missed = create(:order, store:, completed_at: 10.minutes.ago)
    create(:order, store:, completed_at: 2.hours.ago)                  # before the chat was linked
    create(:order, store:, completed_at: 10.minutes.ago, status: 'canceled')
    sent = create(:order, store:, completed_at: 10.minutes.ago)
    ConnectMarket::OrderNotices::Notice.create!(order: sent, chat:, sent_at: Time.current)
    create(:order, store:, completed_at: 30.seconds.ago)               # too recent

    expect { described_class.perform_now }
      .to have_enqueued_job(ConnectMarket::OrderNotices::DeliverJob).with(missed.id, chat.id).exactly(:once)
  end

  it 'does nothing without a token' do
    allow(ENV).to receive(:[]).with('CONNECT_TELEGRAM_BOT_TOKEN').and_return(nil)
    chat
    create(:order, store:, completed_at: 10.minutes.ago)

    expect { described_class.perform_now }.not_to have_enqueued_job(ConnectMarket::OrderNotices::DeliverJob)
  end
end
