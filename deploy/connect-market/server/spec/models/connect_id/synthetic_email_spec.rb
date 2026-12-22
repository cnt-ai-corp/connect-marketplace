require 'rails_helper'

RSpec.describe ConnectId::SyntheticEmail do
  let(:mailer) do
    Class.new(ActionMailer::Base) do
      def self.name = 'ConnectIdTestMailer'

      def notice(to)
        mail(from: 'shop@market.test', to: to, subject: 'Order confirmed', body: 'Thanks')
      end
    end
  end

  def deliver(to)
    ActionMailer::Base.deliveries.clear
    mailer.notice(to).deliver_now
    ActionMailer::Base.deliveries
  end

  it 'never sends mail to an address that receives none' do
    expect(deliver('42@no-email.id.cnt.me')).to be_empty
    expect(deliver('79161234567@phone.id.cnt.me')).to be_empty
  end

  it 'never sends mail to a phone number on cnt.me' do
    expect(deliver('79161234567@cnt.me')).to be_empty
  end

  it 'still sends to real recipients of the same message' do
    expect(deliver(['ada@cnt.test', '42@no-email.id.cnt.me']).first.to).to eq(['ada@cnt.test'])
  end

  it 'sends to real cnt.me mailboxes, including short numeric ones' do
    expect(deliver('ada@cnt.me')).not_to be_empty
    expect(deliver('123@cnt.me')).not_to be_empty
  end

  it 'recognises phone addresses only in the phone forms' do
    expect(described_class.phone_address?('79161234567@cnt.me')).to be(true)
    expect(described_class.phone_address?(' 79161234567@phone.id.cnt.me ')).to be(true)
    expect(described_class.phone_address?('ada@cnt.me')).to be(false)
    expect(described_class.phone_address?('123@cnt.me')).to be(false)
  end

  it 'recognises Connect ID test accounts' do
    expect(described_class.test_account?('qa@connect-id.test')).to be(true)
    expect(described_class.test_account?('79990000101@phone.id.cnt.me')).to be(true)
    expect(described_class.test_account?('79990000101@cnt.me')).to be(true)
    expect(described_class.test_account?('79161234567@phone.id.cnt.me')).to be(false)
    expect(described_class.test_account?('ada@example.com')).to be(false)
  end
end
