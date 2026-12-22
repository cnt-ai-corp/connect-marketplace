require 'rails_helper'

RSpec.describe ConnectMarket::Installments::Audience do
  let(:test_customer) { double('customer', prefixed_id: 'user_test1') }
  let(:other_customer) { double('customer', prefixed_id: 'user_other') }

  def purchase_for(customer, **attributes) = double('purchase', customer:, **attributes)

  def set_mode(value)
    described_class.mode = value
  end

  before do
    @previous_mode = described_class.mode
    @previous_customers = described_class.test_customers
    described_class.test_customers = ['user_test1']
  end

  after do
    described_class.mode = @previous_mode
    described_class.test_customers = @previous_customers
    ENV.delete('CONNECT_INSTALLMENTS_TEST_CODE')
  end

  describe '.open_to?' do
    it 'is closed to everybody when the mode is off' do
      set_mode('off')
      expect(described_class.open_to?(purchase_for(test_customer))).to be(false)
    end

    it 'is closed to everybody when the mode is empty' do
      set_mode('')
      expect(described_class.open_to?(purchase_for(test_customer))).to be(false)
    end

    it 'is closed to everybody when the mode is unknown' do
      set_mode('beta')
      expect(described_class.open_to?(purchase_for(test_customer))).to be(false)
    end

    it 'is open to everybody when the mode is live' do
      set_mode('live')
      expect(described_class.open_to?(purchase_for(other_customer))).to be(true)
      expect(described_class.open_to?(purchase_for(nil))).to be(true)
    end

    context 'when the mode is test' do
      before { set_mode('test') }

      it 'is open to a listed test customer' do
        expect(described_class.open_to?(purchase_for(test_customer))).to be(true)
      end

      it 'is closed to another customer' do
        expect(described_class.open_to?(purchase_for(other_customer))).to be(false)
      end

      it 'is closed to a guest' do
        expect(described_class.open_to?(purchase_for(nil))).to be(false)
      end

      it 'ignores metadata that claims a test buyer' do
        purchase = purchase_for(nil, metadata: { 'test_buyer' => true })
        expect(described_class.open_to?(purchase)).to be(false)
      end

      it 'is open to a site order whose request is marked as a test buyer' do
        order = site_order(test_buyer: true)
        expect(described_class.open_to?(order)).to be(true)
      end

      it 'is closed to a site order whose request is not marked as a test buyer' do
        order = site_order(test_buyer: false)
        expect(described_class.open_to?(order)).to be(false)
      end
    end
  end

  describe '.preview_code?' do
    let(:code) { 'Qz7-prv-9KfL-2mWd-8Xa4' }

    before { ENV['CONNECT_INSTALLMENTS_TEST_CODE'] = code }

    it 'accepts the right code in test mode' do
      set_mode('test')
      expect(described_class.preview_code?(code)).to be(true)
    end

    it 'refuses a wrong code' do
      set_mode('test')
      expect(described_class.preview_code?('Qz7-prv-9KfL-2mWd-8Xa5')).to be(false)
    end

    it 'refuses an empty code' do
      set_mode('test')
      expect(described_class.preview_code?('')).to be(false)
    end

    it 'refuses nothing at all' do
      set_mode('test')
      expect(described_class.preview_code?(nil)).to be(false)
    end

    it 'refuses a configured code shorter than 20 characters' do
      ENV['CONNECT_INSTALLMENTS_TEST_CODE'] = 'short-code'
      set_mode('test')
      expect(described_class.preview_code?('short-code')).to be(false)
    end

    it 'refuses the right code outside test mode' do
      set_mode('live')
      expect(described_class.preview_code?(code)).to be(false)
    end
  end

  def site_order(test_buyer:)
    store = create(:store, default: true)
    seller = create(:seller, :approved, store:)
    site = ConnectMarket::SellerSites::Provision.call(seller:, domain: 'shop.example.test', code: 'shop')
    order = create(:order, store:, seller:)
    ConnectMarket::Installments::SiteRequest.create!(seller_site: site, key: 'key-1', token: "token-#{test_buyer}",
                                                     order:, test_buyer:)
    order
  end
end
