require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Russian server text' do
  describe 'plural forms' do
    let(:key) { 'connect_market.test_plurals.files' }

    before do
      # I18n placeholders are written %{count}, which the format cop flags.
      # rubocop:disable Style/FormatStringToken
      forms = { one: '%{count} файл', few: '%{count} файла', many: '%{count} файлов', other: '%{count} файла' }
      I18n.backend.store_translations(:ru, connect_market: { test_plurals: { files: forms } })
      # rubocop:enable Style/FormatStringToken
    end

    after { I18n.backend.reload! }

    it 'picks the Russian form for 1, 2, 5 and 21' do
      expect(I18n.t(key, count: 1, locale: :ru)).to eq('1 файл')
      expect(I18n.t(key, count: 2, locale: :ru)).to eq('2 файла')
      expect(I18n.t(key, count: 5, locale: :ru)).to eq('5 файлов')
      expect(I18n.t(key, count: 21, locale: :ru)).to eq('21 файл')
    end
  end

  describe 'API validation in a Russian store', type: :request do
    let!(:store) { create(:store, default: true, default_locale: 'ru') }
    let(:seller) { create(:seller, :approved, store: store) }
    let(:seller_user) { create(:admin_user, :without_admin_role).tap { |user| seller.add_user(user) } }
    let(:token) { Spree::Api::V3::TestingSupport.generate_jwt(seller_user, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_SELLER) }
    let(:headers) { { 'Authorization' => "Bearer #{token}", 'X-Spree-Seller-Id' => seller.prefixed_id } }

    it 'answers an invalid API key with a Russian message' do
      post '/api/v3/seller/connect/api_keys', params: { name: 'Bad key', scopes: ['no_such_permission'] }, headers: headers

      expect(response).to have_http_status(:unprocessable_content)
      expect(JSON.parse(response.body)['error']['message']).to include('содержат неизвестные значения')
    end
  end

  describe 'moved messages' do
    {
      'connect_market.errors.buyer_oauth.sign_in_required' => 'Sign in to approve this request.',
      'connect_market.errors.buyer_oauth.unknown_application' => 'Unknown application.',
      'connect_market.buyer_oauth.default_application_name' => 'An application',
      'connect_market.errors.buyer_agent_apps.sign_in_required' => 'Sign in to see your connected apps.',
      'connect_market.errors.buyer_agent_apps.not_found' => 'Connected app not found.',
      'connect_market.errors.seller_api_keys.cannot_manage_keys' => 'API keys cannot manage API keys.',
      'connect_market.errors.seller_api_keys.cannot_be_used_here' => 'API keys cannot be used here.',
      'connect_market.errors.store_buyer_tokens.refused' => 'This action is not available to connected apps.',
      'connect_market.errors.seller_api_key.scopes_not_list' => 'must be a non-empty list of permissions',
      'connect_market.errors.seller_api_key.scopes_immutable' => 'cannot be changed after creation',
      'connect_market.errors.seller_api_key.not_seller_member' => 'is not a member of this seller',
      'connect_market.errors.seller_api_key.expires_in_past' => 'must be in the future'
    }.each do |key, english|
      it "keeps #{key} in English under en and writes it in Russian under ru" do
        expect(I18n.t(key, locale: :en)).to eq(english)
        expect(I18n.t(key, locale: :ru)).not_to eq(english)
        expect(I18n.t(key, locale: :ru)).to match(/\p{Cyrillic}/)
      end
    end
  end

  describe 'refund reasons' do
    let(:english_store) { create(:store, default: true, default_locale: 'en') }
    let(:russian_store) { create(:store, default_locale: 'ru') }

    it 'reuses an existing English reason without duplicating it' do
      existing = Spree::RefundReason.create!(name: Spree::RefundReason::ORDER_CANCELED_REASON, store: english_store)

      expect(Spree::RefundReason.order_canceled_reason(english_store)).to eq(existing)
      expect(Spree::RefundReason.where(store: english_store, name: Spree::RefundReason::ORDER_CANCELED_REASON).count).to eq(1)
    end

    it 'finds an existing Russian reason' do
      existing = Spree::RefundReason.create!(name: 'Заказ отменён', store: russian_store)

      expect(Spree::RefundReason.order_canceled_reason(russian_store)).to eq(existing)
    end

    it 'creates a missing reason in Russian for a Russian store' do
      reason = Spree::RefundReason.shipment_canceled_reason(russian_store)

      expect(reason.name).to eq('Отправление отменено')
    end

    it 'creates a missing reason in English for an English store' do
      reason = Spree::RefundReason.return_processing_reason(english_store)

      expect(reason.name).to eq(Spree::RefundReason::RETURN_PROCESSING_REASON)
    end
  end
end
