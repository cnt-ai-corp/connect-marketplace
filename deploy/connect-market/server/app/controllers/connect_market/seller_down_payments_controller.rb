module ConnectMarket
  # Down payments the seller's buyers still owe. The seller confirms receipt on the installment page, not here.
  # Buyer names, phones and addresses are never part of the answer.
  class SellerDownPaymentsController < Spree::Api::V3::Seller::BaseController
    scoped_resource :seller_profile

    LIMIT = 100

    def index
      operations = Installments::Operation.waiting_for_down_payment
                                          .where(seller: current_seller)
                                          .where.not(payment_session_id: nil)
                                          .includes(payment_session: [{ order: { line_items: :product } },
                                                                      { cart: { line_items: :product } }])
                                          .order(down_payment_expires_at: :asc)
                                          .limit(LIMIT)

      render json: { data: operations.map { |operation| row(operation) } }
    end

    private

    def row(operation)
      session = operation.payment_session
      {
        id: session.prefixed_id,
        amount: operation.down_payment_minor,
        currency: session.currency,
        total: Spree::Money::Rounding.format(session.amount, session.currency),
        expires_at: operation.down_payment_expires_at&.iso8601,
        state: operation.down_payment_state,
        claimed_at: operation.down_payment_claimed_at&.iso8601,
        created_at: session.created_at&.iso8601,
        items: items(session),
        url: operation.down_payment_seller_url
      }
    end

    def items(session)
      session.owner&.line_items&.map { |line| { name: line.name, quantity: line.quantity } } || []
    end
  end
end
