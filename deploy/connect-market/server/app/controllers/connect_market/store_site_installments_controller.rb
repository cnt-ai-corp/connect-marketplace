module ConnectMarket
  # Installment contracts a buyer starts on a seller's website. The buyer goes
  # to the installment partner, and the status is read back here by the token
  # only. Nothing about the buyer is ever sent back.
  class StoreSiteInstallmentsController < Spree::Api::V3::Store::BaseController
    PREVIEW_HEADER = 'X-Connect-Installments-Preview'.freeze
    STATUSES = {
      'open' => 'waiting', 'signed' => 'finishing', 'completed' => 'completed',
      'declined' => 'declined', 'expired' => 'declined', 'canceled' => 'declined',
      'canceling' => 'checking', 'review' => 'checking', 'returning' => 'completed', 'returned' => 'completed'
    }.freeze
    LIVE_STATES = %w[open signed review canceling].freeze
    REFRESH_AFTER = 5.seconds

    rate_limit to: 60, within: 1.minute, name: 'connect_site_installments', only: :create,
               by: -> { current_api_key&.id || request.remote_ip }, store: Rails.cache,
               with: -> { render_rate_limited(limit: 60) }

    rate_limit to: 120, within: 1.minute, name: 'connect_site_installment_programs', only: :programs,
               by: -> { current_api_key&.id || request.remote_ip }, store: Rails.cache,
               with: -> { render_rate_limited(limit: 120) }

    before_action { response.headers['Cache-Control'] = 'no-store' }

    def create
      site = current_site
      return render_not_found unless site

      outcome = ConnectMarket::SellerSites::StartInstallment.call(
        site: site, key: params[:key], items: order_items, contact: contact_params, preview_code: preview_code,
        program: params[:program], replaces: params[:replaces]
      )
      # An empty body: the storefront reads a missing data key as "try again".
      return render json: {}, status: :accepted if outcome.state == :pending

      render json: { data: start_payload(outcome.request) }, status: :created
    rescue ConnectMarket::SellerSites::StartInstallment::Unavailable => e
      render_error(code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:gateway_error], message: e.message,
                   status: :service_unavailable)
    rescue ConnectMarket::SellerSites::PlaceOrder::Error, ConnectMarket::SellerSites::StartInstallment::Error => e
      render_error(code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:resource_invalid], message: e.message,
                   status: :unprocessable_content)
    end

    def show
      installment = installment_request
      return render_not_found unless installment

      refresh(installment)
      render json: { data: state_payload(installment.reload) }
    end

    def availability
      site = current_site
      return render_not_found unless site

      render json: { data: { available: ConnectMarket::SellerSites::StartInstallment.open_for_site?(site: site, preview_code: preview_code) } }
    end

    # The kinds offered for the lines the buyer picked. An empty list is not an error.
    def programs
      site = current_site
      return render_not_found unless site

      render json: { data: ConnectMarket::SellerSites::StartInstallment.programs(site: site, items: order_items, preview_code: preview_code) }
    rescue ConnectMarket::SellerSites::PlaceOrder::Error => e
      render_error(code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:resource_invalid], message: e.message,
                   status: :unprocessable_content)
    rescue ConnectMarket::Installments::Client::Unavailable
      render_error(code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:gateway_error],
                   message: I18n.t('connect_market.errors.site_installments.unavailable'),
                   status: :service_unavailable)
    end

    private

    def current_site
      channel = current_api_key&.channel
      channel && ConnectMarket::SellerSite.for_channel(channel)
    end

    def installment_request
      site = current_site
      site && ConnectMarket::Installments::SiteRequest.find_by(seller_site: site, token: params[:token])
    end

    def preview_code
      request.headers[PREVIEW_HEADER]
    end

    # Reads the gateway for a contract still open, at most once per
    # REFRESH_AFTER, so many buyers polling do not each call the gateway.
    def refresh(installment)
      operation = installment.operation
      session = operation&.payment_session
      return unless session && LIVE_STATES.include?(operation.state)
      return if operation.last_checked_at && operation.last_checked_at > REFRESH_AFTER.ago

      ConnectMarket::Installments::Sync.call(session)
    rescue ConnectMarket::Installments::Client::Unavailable
      nil
    rescue ConnectMarket::Installments::Client::Refused
      # Marked as checked, so polling does not ask the refusing gateway again.
      operation.update!(last_checked_at: Time.current)
      operation.gateway_refused!(source: 'connect_market.installments.status')
      nil
    rescue ConnectMarket::Installments::Client::Error => error
      # The buyer keeps the last known state. The report carries no buyer data.
      Rails.error.report(error.class.new('Installment status could not be read'), handled: true,
                         source: 'connect_market.installments.status',
                         context: { operation_id: operation&.operation_id })
      nil
    end

    def start_payload(installment)
      total, currency = total_of(installment)
      {
        token: installment.token,
        redirect_url: installment.operation&.payment_session&.external_data&.[]('redirect_url'),
        qr_url: qr_url(installment.operation),
        total: total,
        currency: currency,
        status: status_of(installment.operation)
      }
    end

    def state_payload(installment)
      operation = installment.operation
      order = installment.order
      total, currency = total_of(installment)
      status = status_of(operation)
      {
        status: status,
        order_number: status == 'completed' && order&.completed? ? order.number : nil,
        total: total,
        currency: currency,
        program: operation&.program,
        continue_url: continue_url(operation),
        summary: operation&.summary,
        expired: operation&.state == 'expired',
        awaiting_customer: awaiting_customer?(operation),
        qr_url: qr_url(operation),
        returned: operation&.state == 'returned',
        down_payment: down_payment_payload(operation)
      }
    end

    def down_payment_payload(operation)
      return nil unless operation&.waiting_for_down_payment?

      ConnectMarket::Installments::DownPayment.payload(
        amount_minor: operation.down_payment_minor, state: operation.down_payment_state,
        expires_at: operation.down_payment_expires_at,
        claimed_at: operation.down_payment_claimed_at
      )
    end

    def status_of(operation)
      operation ? STATUSES.fetch(operation.state, 'checking') : 'waiting'
    end

    # Signed, but the buyer still has a step of their own to take on their device.
    def awaiting_customer?(operation)
      operation&.state == 'signed' && operation.payment_session&.external_data&.[]('awaiting_customer') == true
    end

    # The buyer may go back to the contract only while it is open, or waits for the buyer, and in time.
    # A waiting down payment keeps the link for as long as it waits, even after the session has expired: the buyer still has to pay the seller.
    def continue_url(operation)
      session = operation&.payment_session
      return nil unless session
      return nil unless operation.waiting_for_down_payment? ||
                        ((operation.state == 'open' || awaiting_customer?(operation)) && !session.expired?)

      url = session.external_data&.[]('redirect_url')
      url if url.is_a?(String) && url.start_with?('https://')
    end

    # The QR link is shown on the same terms as continue_url, and only while the feature is on.
    def qr_url(operation)
      session = operation&.payment_session
      return nil unless ConnectMarket::Installments::QrCode.enabled? && session
      return nil unless operation.state == 'open' || awaiting_customer?(operation)
      return nil if session.expired?

      url = session.external_data&.[]('qr_url')
      url if url.is_a?(String) && url.start_with?('https://')
    end


    # The order while it exists, then the payment session: a declined draft
    # is removed, and its contract still answers.
    def total_of(installment)
      order = installment.order
      session = installment.operation&.payment_session
      amount, currency = order ? [order.total, order.currency] : [session&.amount, session&.currency]
      [amount && Spree::Money::Rounding.format(amount, currency), currency]
    end

    # Only variant_id and quantity reach the order. A row's price is never read.
    def order_items
      rows = params[:items]
      return rows unless rows.is_a?(Array)

      rows.map do |row|
        next row unless row.is_a?(ActionController::Parameters)

        { variant_id: row[:variant_id], quantity: row[:quantity] }
      end
    end

    def contact_params
      contact = params[:contact]
      return {} unless contact.respond_to?(:permit)

      contact.permit(:name, :phone, :address, :comment).to_h.symbolize_keys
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
