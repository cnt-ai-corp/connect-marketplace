module ConnectMarket
  # The kinds of installment a buyer may choose for this cart, shown before the
  # buyer picks one. The cart is found the same way as the other cart methods.
  # Another buyer's cart answers as a missing one, so its existence is not shown.
  class StoreInstallmentProgramsController < Spree::Api::V3::Store::BaseController
    include Spree::Api::V3::CartResolvable

    before_action { response.headers['Cache-Control'] = 'no-store' }

    def index
      cart = find_cart
      render json: { data: Installments::Programs.call(cart) }
    rescue Spree::Storefront::AccessDenied
      raise ActiveRecord::RecordNotFound
    rescue ConnectMarket::Installments::Client::Unavailable
      render_error(code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:gateway_error],
                   message: I18n.t('connect_market.errors.site_installments.unavailable'),
                   status: :service_unavailable)
    end
  end
end
