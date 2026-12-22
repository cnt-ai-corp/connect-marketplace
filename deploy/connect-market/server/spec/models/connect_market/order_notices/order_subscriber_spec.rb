require 'rails_helper'

RSpec.describe ConnectMarket::OrderNotices::OrderSubscriber do
  let!(:store) { create(:store, default: true) }
  let(:other_store) { create(:store) }
  let(:order) { create(:order, store:, completed_at: Time.current) }
  let(:event) { Struct.new(:payload).new({ 'id' => order.prefixed_id }) }
  let(:chat) { ConnectMarket::OrderNotices::Chat.create!(store:, chat_id: '-1', linked_at: 1.minute.ago) }
  let(:other_chat) { ConnectMarket::OrderNotices::Chat.create!(store: other_store, chat_id: '-2', linked_at: 1.minute.ago) }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('CONNECT_TELEGRAM_BOT_TOKEN').and_return('bot-test-token-123')
  end

  it 'queues one delivery per active chat of the order\'s store only' do
    chat
    other_chat

    expect { described_class.new.handle(event) }
      .to have_enqueued_job(ConnectMarket::OrderNotices::DeliverJob).with(order.id, chat.id).exactly(:once)
    expect { described_class.new.handle(event) }
      .not_to have_enqueued_job(ConnectMarket::OrderNotices::DeliverJob).with(order.id, other_chat.id)
  end

  it 'queues nothing without a token' do
    allow(ENV).to receive(:[]).with('CONNECT_TELEGRAM_BOT_TOKEN').and_return(nil)
    chat

    expect { described_class.new.handle(event) }.not_to have_enqueued_job(ConnectMarket::OrderNotices::DeliverJob)
  end
end
