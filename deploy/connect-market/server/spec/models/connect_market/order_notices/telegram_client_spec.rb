require 'rails_helper'

RSpec.describe ConnectMarket::OrderNotices::TelegramClient do
  let(:token) { 'bot-test-token-123' }
  let(:url) { "https://api.telegram.org/bot#{token}/sendMessage" }
  let(:client) { described_class.new(token:) }

  def send_message
    client.send_message(chat_id: '1', text: 'hi')
  end

  it 'answers with a server error as Unavailable' do
    stub_request(:post, url).to_return(status: 500, body: '{"ok":false,"error_code":500}')

    expect { send_message }.to raise_error(described_class::Unavailable)
  end

  it 'answers with too many requests as Unavailable' do
    stub_request(:post, url).to_return(status: 429, body: '{"ok":false,"error_code":429,"parameters":{"retry_after":5}}')

    expect { send_message }.to raise_error(described_class::Unavailable)
  end

  it 'answers with a client error as Refused and keeps the code and the new chat id' do
    stub_request(:post, url).to_return(status: 400, body: { ok: false, error_code: 400,
                                                            parameters: { migrate_to_chat_id: -100_555 } }.to_json)

    expect { send_message }.to raise_error(described_class::Refused) { |error|
      expect(error.code).to eq(400)
      expect(error.migrate_to_chat_id).to eq(-100_555)
    }
  end

  it 'answers with an unauthorized or unknown bot token as Misconfigured, without the token' do
    stub_request(:post, url).to_return(status: 401, body: '{"ok":false,"error_code":401}')

    expect { send_message }.to raise_error(described_class::Misconfigured) { |error|
      expect(error.message).not_to include(token)
      expect(error.cause).to be_nil
    }
  end

  it 'answers with not found as Misconfigured' do
    stub_request(:post, url).to_return(status: 404, body: '{"ok":false,"error_code":404}')

    expect { send_message }.to raise_error(described_class::Misconfigured)
  end

  it 'answers with a forbidden chat as Refused, not Misconfigured' do
    stub_request(:post, url).to_return(status: 403, body: '{"ok":false,"error_code":403}')

    expect { send_message }.to raise_error(described_class::Refused) { |error|
      expect(error).not_to be_a(described_class::Misconfigured)
      expect(error.code).to eq(403)
    }
  end

  it 'keeps the token out of the message and the cause of a network error' do
    stub_request(:post, url).to_timeout

    expect { send_message }.to raise_error(described_class::Unavailable) { |error|
      expect(error.message).not_to include(token)
      expect(error.cause).to be_nil
    }
  end

  it 'keeps the token out of a socket error' do
    stub_request(:post, url).to_raise(SocketError.new('getaddrinfo failed'))

    expect { send_message }.to raise_error(described_class::Unavailable) { |error|
      expect(error.message).not_to include(token)
      expect(error.cause).to be_nil
    }
  end
end
