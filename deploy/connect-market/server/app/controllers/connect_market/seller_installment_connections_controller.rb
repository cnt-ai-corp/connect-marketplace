module ConnectMarket
  # Connects the seller's shop to the installment gateway. The gateway's sign-in
  # returns to the callback in the browser, which has no seller token: the state
  # cookie set by create is what ties that return to this browser.
  class SellerInstallmentConnectionsController < Spree::Api::V3::Seller::BaseController
    COOKIE = :connect_installments
    COOKIE_PATH = '/api/v3/seller/connect/installments'.freeze
    UNAVAILABLE_CODE = 'installments_unavailable'.freeze
    RESULTS = { connected: 'connected', denied: 'denied' }.freeze

    include ActionController::Cookies

    scoped_resource :seller_profile
    skip_scope_check! only: :callback
    skip_before_action :set_current_seller_context, only: :callback
    skip_before_action :authenticate_seller!, only: :callback
    before_action :refuse_api_keys, except: :callback
    before_action -> { authorize!(:update, :seller_profile) }, except: :callback
    before_action :require_encryption, only: :create

    def create
      started = ConnectMarket::Installments::ConnectShop.start(seller: current_seller, user: current_user)
      cookies.encrypted[COOKIE] = {
        value: started.state, httponly: true, secure: true, same_site: :lax,
        path: COOKIE_PATH, expires: ConnectMarket::Installments::ConnectionRequest::TTL.from_now
      }
      render json: { data: { authorize_url: started.authorize_url } }
    rescue ConnectMarket::Installments::ConnectShop::NotConfigured, ConnectMarket::Installments::Client::Error
      render_unavailable
    end

    def callback
      state = params[:state].to_s
      seller = ConnectMarket::Installments::ConnectionRequest.find_by(
        state_digest: ConnectMarket::Installments::ConnectionRequest.digest(state)
      )&.seller
      cookie_state = cookies.encrypted[COOKIE].to_s
      cookies.delete(COOKIE, path: COOKIE_PATH)
      return redirect_to_panel(seller, :failed) unless cookie_state.present? && ActiveSupport::SecurityUtils.secure_compare(cookie_state, state)
      return redirect_to_panel(seller, :denied) if params[:error] == 'access_denied'

      outcome = ConnectMarket::Installments::ConnectShop.finish(state:, code: params[:code], request_id: params[:requestId])
      redirect_to_panel(seller, outcome)
    end

    def destroy
      if ConnectMarket::Installments::ConnectShop.disconnect(seller: current_seller) == :unfinished
        return render_error(
          code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:resource_invalid],
          message: I18n.t('connect_market.errors.installments.unfinished_purchases'),
          status: :unprocessable_content
        )
      end

      render json: { data: { status: 'none' } }
    rescue ConnectMarket::Installments::ConnectShop::NotConfigured, ConnectMarket::Installments::Client::Error
      render_unavailable
    end

    private

    # A seller's API key may not connect or disconnect a shop: only a person signs in with the gateway.
    def refuse_api_keys
      return unless request.headers['Authorization'].to_s.split(' ', 2).last.to_s.start_with?(ConnectMarket::SellerApiKey::PREFIX)

      render_error(
        code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:access_denied],
        message: I18n.t('connect_market.errors.seller_api_keys.cannot_be_used_here'),
        status: :forbidden
      )
    end

    def require_encryption
      render_unavailable unless ConnectMarket::Installments::Connection.encryption_ready?
    end

    def render_unavailable
      render_error(
        code: UNAVAILABLE_CODE,
        message: I18n.t('connect_market.errors.installments.unavailable'),
        status: :service_unavailable
      )
    end

    # Returns to the seller's team page of the panel. The installment card is not in the panel yet.
    def redirect_to_panel(seller, outcome)
      store = seller&.store || Spree::Store.default
      page = seller ? "/#{seller.prefixed_id}/settings/team" : ''
      result = RESULTS.fetch(outcome, 'failed')
      redirect_to "#{Spree::Sellers::PanelUrl.call(store:)}#{page}?installments=#{result}", allow_other_host: true
    end
  end
end
