require 'rails_helper'

RSpec.describe ConnectMarket::OrderNotices::Chat do
  let!(:store) { create(:store, default: true) }
  let(:chat_class) { described_class }

  it 'stores only the digest of the link code' do
    code = chat_class.issue_link!(store:)

    row = chat_class.last
    expect(row.link_code_digest).to eq(Digest::SHA256.hexdigest(code))
    expect(row.link_code_digest).not_to eq(code)
    expect(row.link_expires_at).to be_within(1.minute).of(24.hours.from_now)
  end

  it 'links a chat once and clears the code' do
    code = chat_class.issue_link!(store:)

    chat = chat_class.link!(code:, chat_id: -100_123, title: 'Orders')

    expect(chat).to be_active
    expect(chat.chat_id).to eq('-100123')
    expect(chat.title).to eq('Orders')
    expect(chat.link_code_digest).to be_nil
    expect(chat_class.link!(code:, chat_id: 42, title: nil)).to be_nil
  end

  it 'refuses a wrong code' do
    chat_class.issue_link!(store:)

    expect(chat_class.link!(code: 'x' * 32, chat_id: 1, title: nil)).to be_nil
  end

  it 'refuses an expired code' do
    code = chat_class.issue_link!(store:)
    chat_class.last.update!(link_expires_at: 1.second.ago)

    expect(chat_class.link!(code:, chat_id: 1, title: nil)).to be_nil
    expect(chat_class.last).not_to be_active
  end

  it 'returns the existing active row when the same chat links again, and drops the new row' do
    first = chat_class.issue_link!(store:)
    existing = chat_class.link!(code: first, chat_id: 7, title: nil)
    second = chat_class.issue_link!(store:)

    expect { expect(chat_class.link!(code: second, chat_id: 7, title: nil)).to eq(existing) }
      .to change(chat_class, :count).by(-1)
  end

  it 'is not active once revoked' do
    code = chat_class.issue_link!(store:)
    chat = chat_class.link!(code:, chat_id: 9, title: nil)

    chat.update!(revoked_at: Time.current)

    expect(chat_class.active).not_to include(chat)
  end
end
