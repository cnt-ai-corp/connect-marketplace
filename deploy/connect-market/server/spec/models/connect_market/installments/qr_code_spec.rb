require 'rails_helper'

RSpec.describe ConnectMarket::Installments::QrCode do
  around do |example|
    ENV.delete('CONNECT_INSTALLMENTS_QR')
    example.run
  ensure
    ENV.delete('CONNECT_INSTALLMENTS_QR')
  end

  def remote(**attributes)
    ConnectMarket::Installments::Client::Operation.new(
      **{ id: 'or_1', state: 'open', url: 'https://pay.example.test/or_1', expires_at: 30.minutes.from_now,
          amount_minor: 100, currency: 'RUB', cancelable: true, reason: nil }.merge(attributes)
    )
  end

  let(:redirect) { { 'redirect_url' => 'https://pay.example.test/or_1' } }

  it 'is off unless the setting is exactly 1' do
    expect(described_class.enabled?).to be(false)

    ENV['CONNECT_INSTALLMENTS_QR'] = 'true'
    expect(described_class.enabled?).to be(false)
  end

  context 'when the feature is off' do
    it 'adds no QR fields' do
      result = described_class.apply(redirect, remote(qr_url: 'https://qr.example.test/x', awaiting_customer: true))

      expect(result).to eq(redirect)
    end
  end

  context 'when the feature is on' do
    before { ENV['CONNECT_INSTALLMENTS_QR'] = '1' }

    it 'adds the QR link for an open or signed contract' do
      %w[open signed].each do |state|
        result = described_class.apply(redirect, remote(state:, qr_url: 'https://qr.example.test/x'))

        expect(result).to eq(redirect.merge('qr_url' => 'https://qr.example.test/x'))
      end
    end

    it 'adds the waiting flag when the buyer has to act' do
      result = described_class.apply(redirect, remote(state: 'signed', awaiting_customer: true))

      expect(result).to eq(redirect.merge('awaiting_customer' => true))
    end

    it 'removes the QR link when the gateway no longer sends one' do
      result = described_class.apply(redirect.merge('qr_url' => 'https://qr.example.test/x'), remote(qr_url: nil))

      expect(result).to eq(redirect)
    end

    it 'removes the QR link once the contract is completed' do
      result = described_class.apply(redirect.merge('qr_url' => 'https://qr.example.test/x'),
                                     remote(state: 'completed', qr_url: 'https://qr.example.test/x'))

      expect(result).to eq(redirect)
    end

    it 'removes the waiting flag when the buyer no longer has to act, and never touches the redirect address' do
      result = described_class.apply(redirect.merge('awaiting_customer' => true), remote(awaiting_customer: false))

      expect(result).to eq(redirect)
      expect(result['redirect_url']).to eq('https://pay.example.test/or_1')
    end
  end
end
