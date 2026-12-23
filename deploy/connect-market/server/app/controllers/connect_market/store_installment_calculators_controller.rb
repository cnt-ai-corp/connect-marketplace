module ConnectMarket
  # The instalment options for the lines a buyer picks, before any contract
  # exists. A seller's website answers for its seller; the marketplace answers
  # for the single seller of its products. Nothing is ordered here.
  class StoreInstallmentCalculatorsController < Spree::Api::V3::Store::BaseController
    MAX_ITEMS = 50
    MAX_QUANTITY = 99

    # The marketplace storefront sends every buyer's request with one key, so the limit is for the whole shop.
    rate_limit to: 600, within: 1.minute, name: 'connect_installment_calculator', only: :create,
               by: -> { current_api_key&.id || request.remote_ip }, store: Rails.cache,
               with: -> { render_rate_limited(limit: 600) }

    before_action { response.headers['Cache-Control'] = 'no-store' }

    def create
      site = current_site
      # Checked first, for a website and the marketplace alike. A website with the right preview code is the only exception.
      return render_options(Installments::Calculator::EMPTY) unless payment_method_active? || preview_site?(site)

      item_rows
      result = site ? site_options(site) : marketplace_options
      render_options(result)
    rescue ConnectMarket::Installments::Client::Unavailable
      render_error(code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:gateway_error],
                   message: I18n.t('connect_market.errors.site_installments.unavailable'),
                   status: :service_unavailable)
    rescue ConnectMarket::SellerSites::PlaceOrder::Error => e
      render_error(code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:resource_invalid], message: e.message,
                   status: :unprocessable_content)
    end

    private

    def current_site
      channel = current_api_key&.channel
      channel && ConnectMarket::SellerSite.for_channel(channel)
    end

    def preview_code
      request.headers[StoreSiteInstallmentsController::PREVIEW_HEADER]
    end

    def preview_site?(site)
      site.present? && Installments::Audience.preview_code?(preview_code)
    end

    def payment_method_active?
      Spree::PaymentMethod.active.where(type: Installments::ConnectShop::GATEWAY_TYPE).exists?
    end

    def site_options(site)
      return Installments::Calculator::EMPTY unless SellerSites::StartInstallment.open_for_site?(site: site, preview_code: preview_code)

      lines = SellerSites::SiteLines.call(site: site, items: item_rows)
      Installments::Calculator.call(account: Installments::Account.find_by(seller: site.seller), lines: lines)
    end

    def marketplace_options
      return Installments::Calculator::EMPTY unless Installments::Audience.current_mode == 'live'

      variants = item_rows.map { |row| current_store.variants.not_deleted.find_by_prefix_id(row[:variant_id]) }
      return Installments::Calculator::EMPTY unless variants.all? { |variant| variant&.available? }

      seller_ids = variants.map { |variant| variant.product.seller_id }.uniq
      return Installments::Calculator::EMPTY unless seller_ids.one? && seller_ids.first.present?

      account = Installments::Account.find_by(seller_id: seller_ids.first)
      return Installments::Calculator::EMPTY if account&.test_connection_for_live_audience?

      Installments::Calculator.call(account: account, lines: item_rows)
    end

    # Only the variant and the quantity are read. A row's price is never used.
    def item_rows
      @item_rows ||= begin
        rows = params[:items]
        raise SellerSites::PlaceOrder::Error, I18n.t('connect_market.errors.site_orders.items_invalid') unless rows.is_a?(Array) && rows.size.between?(1, MAX_ITEMS)

        rows.map { |row| item_row(row) }
      end
    end

    def item_row(row)
      raise SellerSites::PlaceOrder::Error, I18n.t('connect_market.errors.site_orders.items_invalid') unless row.is_a?(ActionController::Parameters)

      variant_id = row[:variant_id]
      quantity = row[:quantity]
      raise SellerSites::PlaceOrder::Error, I18n.t('connect_market.errors.site_orders.items_invalid') unless variant_id.is_a?(String)
      raise SellerSites::PlaceOrder::Error, I18n.t('connect_market.errors.site_orders.quantity_invalid') unless quantity.is_a?(Integer) && quantity.between?(1, MAX_QUANTITY)

      { variant_id: variant_id, quantity: quantity }
    end

    def render_options(result)
      render json: { data: { valid_until: result[:valid_until]&.iso8601, options: result[:options] } }
    end
  end
end
