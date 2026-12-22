module ConnectMarket
  # The installment of a marketplace order, for the buyer who placed it, a guest
  # holding the order's token, and the store's staff. The order is found by the
  # store's own order lookup, so another buyer's order answers as missing.
  class StoreOrderInstallmentsController < Spree::Api::V3::Store::OrdersController
    before_action { response.headers['Cache-Control'] = 'no-store' }

    # GET /api/v3/store/connect/orders/:id/installment
    def show
      return render json: { data: nil } if @order.is_a?(Spree::OrderGroup)

      operation = Installments::Operation.where(payment_session_id: @order.payment_sessions.select(:id)).order(:id).last
      return render json: { data: nil } unless operation

      render json: { data: { program: operation.program, summary: operation.summary } }
    end
  end
end
