module ConnectMarket
  # Orders a buyer starts on a seller's website. The site comes from the channel
  # bound to the publishable key, as in StoreSitesController.
  class StoreSiteOrdersController < Spree::Api::V3::Store::BaseController
    rate_limit to: 60, within: 1.minute, name: 'connect_site_orders', only: :create,
               by: -> { current_api_key&.id || request.remote_ip }, store: Rails.cache,
               with: -> { render_rate_limited(limit: 60) }

    def create
      channel = current_api_key&.channel
      site = channel && ConnectMarket::SellerSite.for_channel(channel)
      return render_not_found unless site

      outcome = ConnectMarket::SellerSites::PlaceOrder.call(site: site, reference: params[:reference],
                                                            messenger: params[:messenger], items: order_items)
      return render json: { data: { reference: params[:reference] } }, status: :accepted if outcome.state == :pending

      render json: { data: order_payload(outcome.order) }, status: outcome.state == :created ? :created : :ok
    rescue ConnectMarket::SellerSites::PlaceOrder::Error => e
      render_error(code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:resource_invalid], message: e.message,
                   status: :unprocessable_content)
    end

    private

    # Only variant_id and quantity reach the order. A row's price is never read.
    def order_items
      rows = params[:items]
      return rows unless rows.is_a?(Array)

      rows.map do |row|
        next row unless row.is_a?(ActionController::Parameters)

        { variant_id: row[:variant_id], quantity: row[:quantity] }
      end
    end

    def order_payload(order)
      {
        number: order.number,
        reference: params[:reference],
        total: Spree::Money::Rounding.format(order.total, order.currency),
        currency: order.currency
      }
    end

    def render_not_found
      render_error(
        code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:record_not_found],
        message: I18n.t('connect_market.errors.seller_sites.not_found'),
        status: :not_found
      )
    end
  end
end
