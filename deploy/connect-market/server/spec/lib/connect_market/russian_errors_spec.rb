require 'rails_helper'
require 'spree/api/testing_support/v3/base'

RSpec.describe 'Russian API errors' do
  # set_locale leaves the request's locale on the thread.
  around { |example| I18n.with_locale(I18n.locale) { example.run } }

  templates = I18n.t('connect_market.api_messages', locale: :en)

  def error
    JSON.parse(response.body).fetch('error')
  end

  describe 'mapped upstream texts' do
    # Adjacent literals joined, so a message split over two lines is found.
    files = [Spree::Api::Engine, Spree::Core::Engine].flat_map { |engine| Dir[engine.root.join('app/**/*.rb').to_s] }
    sources = files.map { |file| File.read(file).gsub(/['"]\s*\\\n\s*['"]/, '') }.join("\n")

    templates.each do |key, english|
      prefix, suffix = english.split(ConnectMarket::RussianApiErrors::DETAIL, 2)
      literals = suffix ? ["\"#{prefix}\#{"] : ["'#{english}'", "\"#{english}\""]

      it "still finds #{key} in Spree and has its Russian text" do
        expect(literals.any? { |literal| sources.include?(literal) }).to be(true), "not in Spree any more: #{english}"
        expect(I18n.t("connect_market.api_messages.#{key}", locale: :ru, detail: 'x')).to match(/\p{Cyrillic}/)
      end
    end

    it 'keeps the variable part' do
      message = ConnectMarket::RussianApiErrors.translate('Missing permission: read_orders, read_products', :ru)

      expect(message).to eq('Не хватает права: read_orders, read_products')
    end

    it 'passes unknown text, English requests and non-strings through' do
      expect(ConnectMarket::RussianApiErrors.translate('Something new', :ru)).to eq('Something new')
      expect(ConnectMarket::RussianApiErrors.translate('Invalid password', :en)).to eq('Invalid password')
      expect(ConnectMarket::RussianApiErrors.translate(:invalid_password, :ru)).to eq(:invalid_password)
    end

    it 'translates the rate limit answer and keeps its code, status and headers' do
      controller = Spree::Api::V3::Admin::AuthController.new
      controller.set_request!(ActionDispatch::TestRequest.create)
      controller.set_response!(ActionDispatch::Response.new)
      allow(controller).to receive(:current_locale).and_return('ru')

      controller.send(:render_rate_limited, limit: 5)

      expect(controller.response.status).to eq(429)
      expect(controller.response.headers['X-RateLimit-Limit']).to eq('5')
      expect(JSON.parse(controller.response.body)['error']).to eq(
        'code' => 'rate_limit_exceeded', 'message' => 'Слишком много запросов. Повторите попытку позже.'
      )
    end
  end

  describe 'requests to a Russian store', type: :request do
    let!(:store) { create(:store, default: true, default_locale: 'ru', supported_locales: 'en,ru') }
    let(:admin) { create(:admin_user) }
    let(:english) { { 'X-Spree-Locale' => 'en' } }

    describe 'password sign-in' do
      around do |example|
        registries = [Spree.admin_authentication_strategies, Spree.seller_authentication_strategies]
        added = registries.reject { |registry| registry.key?(:email) }
        added.each { |registry| registry.add(:email, Spree::Authentication::Strategies::EmailPasswordStrategy) }
        example.run
      ensure
        added&.each { |registry| registry.remove(:email) }
      end

      def sign_in(surface, email:, password:, headers: {})
        post "/api/v3/#{surface}/auth/login", params: { email: email, password: password }, headers: headers
      end

      %w[admin seller].each do |surface|
        it "answers a wrong password and an unknown address the same way on #{surface}" do
          sign_in(surface, email: admin.email, password: 'wrong-password')
          wrong_password = [response.status, error]
          sign_in(surface, email: 'nobody@example.com', password: 'wrong-password')

          expect([response.status, error]).to eq(wrong_password)
          expect(wrong_password).to eq([401, { 'code' => 'authentication_failed', 'message' => 'Неверная почта или пароль' }])
        end
      end

      it 'keeps the English wording for an English request' do
        sign_in('admin', email: admin.email, password: 'wrong-password', headers: english)

        expect(error).to eq('code' => 'authentication_failed', 'message' => 'Invalid email or password')
      end

      it 'translates the lockout answer' do
        allow(Spree::Authentication::Lockout).to receive(:check).and_return(:locked)

        sign_in('admin', email: admin.email, password: 'wrong-password')

        expect(response).to have_http_status(:unauthorized)
        expect(error['message']).to eq('Учётная запись временно заблокирована. Повторите попытку позже.')
      end
    end

    # Rendered by a before_action, so the request's locale must be known by then.
    it 'asks a visitor without a token to sign in' do
      get '/api/v3/admin/products'

      expect(response).to have_http_status(:unauthorized)
      expect(error).to eq('code' => 'authentication_required', 'message' => 'Требуется вход')

      get '/api/v3/admin/products', headers: english

      expect(error).to eq('code' => 'authentication_required', 'message' => 'Authentication required')
    end

    it 'translates a refresh without the cookie' do
      post '/api/v3/admin/auth/refresh'

      expect(response).to have_http_status(:unauthorized)
      expect(error).to eq('code' => 'invalid_refresh_token', 'message' => 'Сеанс не найден. Войдите заново.')

      post '/api/v3/admin/auth/refresh', headers: english

      expect(error).to eq('code' => 'invalid_refresh_token', 'message' => 'Refresh token cookie missing')
    end

    describe 'a record that is not found' do
      let(:headers) do
        token = Spree::Api::V3::TestingSupport.generate_jwt(admin, audience: Spree::Api::V3::JwtAuthentication::JWT_AUDIENCE_ADMIN)
        { 'Authorization' => "Bearer #{token}", 'X-Spree-Store-Id' => store.prefixed_id }
      end

      it 'names the model in Russian' do
        get '/api/v3/admin/products/prod_missing', headers: headers

        expect(response).to have_http_status(:not_found)
        expect(error).to eq('code' => 'record_not_found', 'message' => 'Товар: запись не найдена')
      end

      it 'keeps the English wording for an English request' do
        get '/api/v3/admin/products/prod_missing', headers: headers.merge(english)

        expect(error).to eq('code' => 'record_not_found', 'message' => 'Product not found')
      end

      it 'keeps the hint about database numbers' do
        get '/api/v3/admin/products/123', headers: headers

        expect(error['message']).to start_with('Товар: запись не найдена. Идентификаторы')
      end

      it 'keeps the cart label' do
        api_key = create(:api_key, :publishable, store: store)

        get '/api/v3/store/carts/cart_missing', headers: { 'X-Spree-API-Key' => api_key.token }

        expect(response).to have_http_status(:not_found)
        expect(error).to eq('code' => 'record_not_found', 'message' => 'Корзина: запись не найдена')
      end
    end
  end

  describe 'names' do
    it 'keeps the English field names' do
      I18n.with_locale(:en) do
        expect(Spree::Invitation.human_attribute_name(:invitee)).to eq('Invitee')
        expect(Spree::Invitation.human_attribute_name(:email)).to eq('Email')
      end
    end

    it 'names the invitation and email fields in Russian' do
      I18n.with_locale(:ru) do
        expect(Spree::Invitation.human_attribute_name(:invitee)).to eq('Приглашаемый')
        [Spree::Invitation, Spree::Customer, Spree::AdminUser].each do |model|
          expect(model.human_attribute_name(:email)).to eq('Электронная почта')
        end
      end
    end

    it 'has a Russian name for every record the API serves' do
      Rails.application.eager_load!
      models = Spree::Api::V3::BaseController.descendants.filter_map do |controller|
        instance = controller.new
        model = instance.send(:model_class) if instance.respond_to?(:model_class, true)
        model if model.respond_to?(:model_name)
      rescue NotImplementedError, NoMethodError
        nil
      end

      missing = models.uniq.reject { |model| I18n.exists?("activerecord.models.#{model.model_name.i18n_key}", :ru, fallback: false) }

      expect(models.size).to be > 50
      expect(missing.map(&:name)).to eq([])
    end
  end

  describe 'the seeded first administrator' do
    it 'is not named after Spree' do
      env = { 'ADMIN_EMAIL' => 'owner@example.com', 'ADMIN_PASSWORD' => 'a-long-test-password' }
      previous = [*env.keys, 'ADMIN_FIRST_NAME'].to_h { |key| [key, ENV.fetch(key, nil)] }
      ENV.update(env)
      ENV.delete('ADMIN_FIRST_NAME')
      load Rails.root.join('config/initializers/connect_market_admin_name.rb')

      Spree::Seeds::AdminUser.call

      expect(Spree::AdminUser.find_by!(email: env['ADMIN_EMAIL']).full_name).to eq('Connect Market Admin')
    ensure
      previous&.each { |key, value| ENV[key] = value }
    end
  end
end
