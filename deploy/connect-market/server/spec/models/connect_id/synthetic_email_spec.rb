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

  it 'still sends to real recipients of the same message' do
    expect(deliver(['ada@cnt.test', '42@no-email.id.cnt.me']).first.to).to eq(['ada@cnt.test'])
  end

  it 'recognises Connect ID test accounts' do
    expect(described_class.test_account?('qa@connect-id.test')).to be(true)
    expect(described_class.test_account?('79990000101@phone.id.cnt.me')).to be(true)
    expect(described_class.test_account?('79161234567@phone.id.cnt.me')).to be(false)
    expect(described_class.test_account?('ada@example.com')).to be(false)
  end
end
