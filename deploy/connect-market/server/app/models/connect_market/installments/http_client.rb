require 'net/http'

module ConnectMarket
  module Installments
    # The gateway over HTTPS. Merchant calls use the key of the connection that
    # owns the order. Connection calls use the platform's own credentials.
    #
    # Inside this class a bare `Operation` is the database model, so the
    # gateway's value type is always written `Client::Operation`.
    class HttpClient < Client
      ENV_KEYS = %w[CONNECT_INSTALLMENTS_API_URL CONNECT_INSTALLMENTS_PLATFORM_ID CONNECT_INSTALLMENTS_PLATFORM_SECRET].freeze
      OPEN_TIMEOUT = 3
      READ_TIMEOUT = 10
      SIGNATURE_TOLERANCE = 300 # seconds
      TITLE_LIMIT = 200
      QUICK_READ_TIMEOUT = 3 # seconds, for reads the storefront waits on
      CALCULATOR_INTERVALS = { 'week' => 'week', 'two_weeks' => 'two_weeks', 'month' => 'month' }.freeze
      STATE_MAP = {
        'open' => 'open', 'processing' => 'signed', 'completed' => 'completed',
        'canceling' => 'canceling', 'canceled' => 'canceled', 'expired' => 'expired',
        'returning' => 'returning', 'returned' => 'returned'
      }.freeze
      CANCEL_REFUSED_CODES = %w[already_fulfilled not_cancelable].freeze
      CANCELED_STATUSES = %w[canceled expired].freeze
      REQUEST_ID_FORMAT = /\A[A-Za-z0-9_-]{1,64}\z/
      NETWORK_ERRORS = [
        Net::OpenTimeout, Net::ReadTimeout, Net::ProtocolError, SocketError, SystemCallError,
        IOError, OpenSSL::SSL::SSLError, Timeout::Error
      ].freeze

      # Nil unless all three settings are present and the address is usable.
      # A bad address must not stop the marketplace from booting, so it is
      # logged without the value: the value may be a secret typed by mistake.
      def self.from_env
        return unless ENV_KEYS.all? { |key| ENV[key].present? }

        new(api_url: ENV.fetch('CONNECT_INSTALLMENTS_API_URL'),
            platform_id: ENV.fetch('CONNECT_INSTALLMENTS_PLATFORM_ID'),
            platform_secret: ENV.fetch('CONNECT_INSTALLMENTS_PLATFORM_SECRET'))
      rescue ArgumentError, URI::Error
        Rails.logger.error('installments are not configured: bad API address')
        nil
      end

      def initialize(api_url:, platform_id:, platform_secret:)
        @api_uri = URI(api_url)
        raise ArgumentError, 'installments API must be an https address' unless @api_uri.scheme == 'https' && @api_uri.host.present?

        @platform_auth = "Basic #{Base64.strict_encode64("#{platform_id}:#{platform_secret}")}"
      end

      def create(request, idempotency_key:)
        connection = Account.find_by(merchant_id: request.fetch(:merchant_id))&.current_connection
        raise Client::Refused, 'no active installment connection' unless connection&.active?

        body = {
          program: request.fetch(:program),
          currency: request.fetch(:currency),
          items: request.fetch(:items).map { |item| item_payload(item) },
          shippingAmount: request.fetch(:shipping_minor),
          discountAmount: request.fetch(:discount_minor),
          merchantReference: request.fetch(:order_reference),
          returnUrl: request.fetch(:return_url)
        }
        status, data = exchange(:post, '/v1/merchant/orders', bearer(connection), idempotency_key:, body:)
        return created(status, data) unless status == 409 && error_code(data) == 'reference_in_use' && data.is_a?(Hash) && data['order'].is_a?(Hash)

        replace_order(connection, operation_from(data['order']), body, idempotency_key)
      end

      def fetch(operation_id)
        data = gateway_call(:get, order_path(operation_id), bearer(operation_connection(operation_id)))
        operation_from(data)
      end

      def programs(request)
        connection = Account.find_by(merchant_id: request.fetch(:merchant_id))&.current_connection
        raise Client::Refused, 'no active installment connection' unless connection&.active?

        data = gateway_call(:post, '/v1/merchant/programs', bearer(connection), read_timeout: QUICK_READ_TIMEOUT, body: {
          currency: request.fetch(:currency),
          items: request.fetch(:items).map { |item| item_payload(item) },
          shippingAmount: request.fetch(:shipping_minor),
          discountAmount: request.fetch(:discount_minor)
        })
        programs_from(data)
      end

      def calculator(request)
        connection = Account.find_by(merchant_id: request.fetch(:merchant_id))&.current_connection
        raise Client::Refused, 'no active installment connection' unless connection&.active?

        data = gateway_call(:post, '/v1/merchant/calculator', bearer(connection), read_timeout: QUICK_READ_TIMEOUT, body: {
          currency: request.fetch(:currency),
          price: request.fetch(:price),
          category: request.fetch(:category)
        })
        calculator_from(data)
      end

      def summary(operation_id)
        data = gateway_call(:get, order_path(operation_id), bearer(operation_connection(operation_id)),
                            read_timeout: QUICK_READ_TIMEOUT)
        summary_from(data['summary'])
      end

      def cancel(operation_id, idempotency_key:)
        status, data = exchange(:post, "#{order_path(operation_id)}/cancel", bearer(operation_connection(operation_id)),
                                idempotency_key:, body: {})
        cancel_outcome(status, data)
      end

      def fulfill(operation_id, idempotency_key:)
        status, data = exchange(:post, "#{order_path(operation_id)}/fulfill", bearer(operation_connection(operation_id)),
                                idempotency_key:, body: {})
        return :accepted if status.between?(200, 299)
        return :refused if status == 409 && error_code(data) == 'invalid_state'

        raise refusal(status, data)
      end

      # The 409 codes are read before refusal(), because operation_busy may come
      # with retryable: true and would otherwise be taken for a plain outage.
      def return_goods(operation_id, idempotency_key:)
        status, data = exchange(:post, "#{order_path(operation_id)}/return", bearer(operation_connection(operation_id)),
                                idempotency_key:, body: {})
        return_outcome(status, data)
      end

      # Checks the signature of a webhook. The connection is named in the body,
      # so the body is read first, and its signature is checked with that secret.
      def verify_event(raw_body, headers)
        timestamp = Integer(headers['Connect-Timestamp'].to_s, exception: false)
        if timestamp.nil? || (Time.now.to_i - timestamp).abs > SIGNATURE_TOLERANCE
          raise Client::SignatureError, 'stale or missing timestamp'
        end

        payload = parse_event(raw_body)
        connection = Connection.active.find_by(connection_id: payload['connectionId'].to_s)
        raise Client::SignatureError, 'unknown connection' unless connection&.webhook_secret.present?

        expected = OpenSSL::HMAC.hexdigest('SHA256', connection.webhook_secret, "#{timestamp}.#{raw_body}")
        supplied = headers['Connect-Signature'].to_s.split(',').map(&:strip).filter_map do |part|
          part.delete_prefix('v1=') if part.start_with?('v1=')
        end
        unless supplied.any? { |signature| ActiveSupport::SecurityUtils.secure_compare(signature, expected) }
          raise Client::SignatureError, 'signature mismatch'
        end

        Client::Event.new(id: payload.fetch('eventId'), operation_id: payload.fetch('orderId'),
                          occurred_at: Time.iso8601(payload.fetch('occurredAt')))
      rescue KeyError, ArgumentError, TypeError
        raise Client::SignatureError, 'malformed event', cause: nil
      end

      # Platform calls, used by ConnectShop. Each returns the parsed answer.
      def start_request(body)
        platform_call('/v1/connect/requests', body)
      end

      def exchange_code(body)
        platform_call('/v1/connect/token', body)
      end

      def revoke_connection(connection_id)
        platform_call("/v1/connect/connections/#{escape(connection_id)}/revoke", {})
      end

      private

      def operation_connection(operation_id)
        connection = Operation.find_by(operation_id:)&.installment_connection
        raise Client::Refused, 'unknown installment operation' unless connection&.active?

        connection
      end

      def created(status, data)
        return operation_from(data) if status.between?(200, 299) && data.is_a?(Hash)
        raise Client::Unavailable, 'installments gateway sent an unreadable answer', cause: nil if status.between?(200, 299)

        raise refusal(status, data)
      end

      # The gateway already holds a contract for this purchase number, made
      # by an earlier request whose answer was lost. It is canceled only when
      # the buyer has not paid for it and has not signed it; then the same
      # purchase is created once more. A second refusal waits for the next try.
      def replace_order(connection, prior, body, idempotency_key)
        return cancel_and_create(connection, prior, body, idempotency_key) if replaceable?(prior)
        raise Client::Refused, 'installment purchase is already completed' if %w[completed returning returned].include?(prior.state)

        raise Client::Unavailable, 'previous installment order is still being processed'
      end

      def replaceable?(prior)
        prior.state == 'open' || (prior.state == 'signed' && prior.awaiting_customer)
      end

      def cancel_and_create(connection, prior, body, idempotency_key)
        status, data = exchange(:post, "#{order_path(prior.id)}/cancel", bearer(connection),
                                idempotency_key: "#{prior.id}-replaced", body: {})
        raise Client::Unavailable, 'previous installment order was not canceled' unless cancel_outcome(status, data) == :canceled

        status, data = exchange(:post, '/v1/merchant/orders', bearer(connection),
                                idempotency_key: "#{idempotency_key}-again", body:)
        raise Client::Unavailable, 'installment reference is still in use' if status == 409 && error_code(data) == 'reference_in_use'

        created(status, data)
      end

      def cancel_outcome(status, data)
        return :refused if status == 409 && CANCEL_REFUSED_CODES.include?(error_code(data))
        return :pending if status == 202
        # An expired contract is gone too, so the buyer may open a new one.
        return (data.is_a?(Hash) && CANCELED_STATUSES.include?(data['status']) ? :canceled : :pending) if status.between?(200, 299)

        raise refusal(status, data)
      end

      def return_outcome(status, data)
        code = error_code(data)
        return (status == 200 && data.is_a?(Hash) && data['status'] == 'returned' ? :returned : :returning) if status.between?(200, 299)
        return :busy if status == 409 && code == 'operation_busy'
        return :payout_in_progress if status == 409 && code == 'payout_in_progress'
        return :refused if status == 409 && code == 'invalid_state'
        return :refused if status == 422 && %w[program_not_available not_available].include?(code)

        raise refusal(status, data)
      end

      def order_path(operation_id)
        "/v1/merchant/orders/#{escape(operation_id)}"
      end

      def bearer(connection)
        "Bearer #{connection.api_key}"
      end

      def item_payload(item)
        { title: item[:title].to_s[0, TITLE_LIMIT], category: item[:category],
          quantity: item[:quantity], amount: item[:amount_minor] }
      end

      def operation_from(data)
        cancelable = data['cancelable'].is_a?(Hash) ? data['cancelable'] : {}
        Client::Operation.new(
          id: data.fetch('orderId'), state: STATE_MAP.fetch(data.fetch('status').to_s, 'review'),
          url: data.fetch('pageUrl'), expires_at: Time.iso8601(data.fetch('expiresAt')),
          amount_minor: Integer(data.fetch('amount')), currency: data.fetch('currency'),
          cancelable: cancelable['allowed'] == true, reason: cancelable['reason'],
          qr_url: qr_url_from(data['qrUrl']), awaiting_customer: data['awaitingCustomer'] == true,
          down_payment: down_payment_from(data['downPayment'])
        )
      rescue KeyError, ArgumentError, TypeError
        raise Client::Unavailable, 'installments gateway sent an unreadable order', cause: nil
      end

      def qr_url_from(value)
        value.is_a?(String) && value.start_with?('https://') ? value : nil
      end

      def down_payment_from(value)
        return nil unless value.is_a?(Hash)

        state = value['state'].to_s
        Client::DownPayment.new(
          amount_minor: whole(value.fetch('amount')),
          state: Client::DOWN_PAYMENT_STATES.include?(state) ? state : 'awaiting',
          expires_at: value['expiresAt'] && Time.iso8601(value['expiresAt']),
          claimed_at: value['customerMarkedAt'] && Time.iso8601(value['customerMarkedAt']),
          seller_url: qr_url_from(value['sellerUrl'])
        )
      end

      # Unknown kinds and unreadable entries are dropped one by one, so one
      # bad entry does not hide the rest. Only a broken list is an error.
      def programs_from(data)
        rows = data.is_a?(Hash) ? data['programs'] : nil
        raise Client::Unavailable, 'installments gateway sent unreadable programs', cause: nil unless rows.is_a?(Array)

        rows.filter_map { |row| program_from(row) }
      end

      def program_from(row)
        return nil unless row.is_a?(Hash) && Client::PROGRAMS.include?(row['program'])

        example = row.fetch('example')
        raise ArgumentError, 'example is not a hash' unless example.is_a?(Hash)

        { program: row['program'], title: row.fetch('title').to_s, subtitle: row.fetch('subtitle').to_s,
          example: { plan_title: example.fetch('planTitle').to_s, down_payment: whole(example.fetch('downPayment')),
                     markup: whole(example.fetch('markup')), total_amount: whole(example.fetch('totalAmount')),
                     schedule: schedule_from(example.fetch('schedule')) } }
      rescue KeyError, ArgumentError, TypeError
        nil
      end

      def calculator_from(data)
        rows = data['options']
        raise Client::Unavailable, 'installments gateway sent an unreadable calculator', cause: nil unless rows.is_a?(Array)

        { valid_until: Time.iso8601(data.fetch('validUntil')), options: rows.filter_map { |row| calculator_option_from(row) } }
      rescue KeyError, ArgumentError, TypeError
        raise Client::Unavailable, 'installments gateway sent an unreadable calculator', cause: nil
      end

      # An option without a selected plan, or of an unknown kind, is dropped. A bad amount drops only its own option.
      def calculator_option_from(row)
        return nil unless row.is_a?(Hash) && row['selected'].is_a?(Hash) && Client::PROGRAMS.include?(row['program'])

        selected = row['selected']
        installments = whole(selected.fetch('installments'))
        return nil if installments < 1

        { program: row['program'], title: row.fetch('title').to_s, down_payment: whole(selected.fetch('downPayment')),
          installments: installments, interval: CALCULATOR_INTERVALS[selected['interval']],
          regular_payment: whole(selected.fetch('regularPayment')), markup: whole(selected.fetch('markup')),
          total_amount: whole(selected.fetch('totalAmount')) }
      rescue KeyError, ArgumentError, TypeError
        nil
      end

      def summary_from(value)
        return nil if value.nil?
        raise ArgumentError, 'summary is not a hash' unless value.is_a?(Hash) && Client::PROGRAMS.include?(value['program'])

        { partner_title: value.fetch('partnerTitle').to_s, program: value.fetch('program'),
          plan_title: value.fetch('planTitle').to_s, down_payment: whole(value.fetch('downPayment')),
          markup: whole(value.fetch('markup')), regular_payment: whole(value.fetch('regularPayment')),
          last_due_date: Date.iso8601(value.fetch('lastDueDate')).iso8601, total_amount: whole(value.fetch('totalAmount')),
          schedule: schedule_from(value.fetch('schedule')) }
      rescue KeyError, ArgumentError, TypeError
        raise Client::Unavailable, 'installments gateway sent an unreadable summary', cause: nil
      end

      def schedule_from(rows)
        raise ArgumentError, 'schedule is not a list' unless rows.is_a?(Array)

        rows.map do |row|
          { n: whole(row.fetch('n')), due_date: Date.iso8601(row.fetch('dueDate')).iso8601, amount: whole(row.fetch('amount')) }
        end
      end

      # Money is whole kopecks from the gateway. A float is refused, not rounded.
      def whole(value)
        raise ArgumentError, 'amount is not a whole number' unless value.is_a?(Integer) && value >= 0

        value
      end

      def gateway_call(method, path, auth, body: nil, idempotency_key: nil, read_timeout: READ_TIMEOUT)
        status, data = exchange(method, path, auth, body:, idempotency_key:, read_timeout:)
        return data if status.between?(200, 299) && data.is_a?(Hash)
        raise Client::Unavailable, 'installments gateway sent an unreadable answer', cause: nil if status.between?(200, 299)

        raise refusal(status, data)
      end

      def platform_call(path, body)
        status, data = exchange(:post, path, @platform_auth, body:)
        return data if status.between?(200, 299) && data.is_a?(Hash)
        raise Client::Unavailable, 'installments gateway sent an unreadable answer', cause: nil if status.between?(200, 299)

        raise refusal(status, data)
      end

      # Returns the status and the parsed body. A body that is not JSON comes back as nil.
      # Redirects are never followed.
      def exchange(method, path, auth, body: nil, idempotency_key: nil, read_timeout: READ_TIMEOUT)
        uri = URI("#{@api_uri.to_s.chomp('/')}#{path}")
        request = (method == :get ? Net::HTTP::Get : Net::HTTP::Post).new(uri)
        request['Accept'] = 'application/json'
        request['Authorization'] = auth
        request['Content-Type'] = 'application/json'
        request['Idempotency-Key'] = idempotency_key if idempotency_key
        request.body = JSON.generate(body) unless body.nil?

        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = true
        http.open_timeout = OPEN_TIMEOUT
        http.read_timeout = read_timeout
        http.max_retries = 0
        response = http.request(request)
        [response.code.to_i, parse_json(response.body)]
      rescue *NETWORK_ERRORS
        raise Client::Unavailable, 'installments gateway is unreachable', cause: nil
      end

      def parse_json(raw)
        JSON.parse(raw.presence || '{}')
      rescue JSON::ParserError
        nil
      end

      def parse_event(raw_body)
        payload = JSON.parse(raw_body.to_s)
        raise Client::SignatureError, 'malformed event' unless payload.is_a?(Hash)

        payload
      rescue JSON::ParserError
        raise Client::SignatureError, 'malformed event', cause: nil
      end

      def error_code(data)
        error = data.is_a?(Hash) ? data['error'] : nil
        error.is_a?(Hash) ? error['code'].to_s : ''
      end

      # Gateway errors that may still succeed later (network, 429, 5xx, retryable,
      # and 3xx, which are not followed) are Unavailable. Other 4xx are final.
      def refusal(status, data)
        error = data.is_a?(Hash) && data['error'].is_a?(Hash) ? data['error'] : {}
        code = error_code(data).then { |value| value.match?(/\A[a-z_]{1,64}\z/) ? value : "" }
        request = request_part(error)
        if status == 429 || status >= 500 || status.between?(300, 399) || error['retryable'] == true
          Client::Unavailable.new("installments gateway unavailable (#{status} #{code}#{request})")
        else
          Client::Refused.new("installments gateway refused (#{status} #{code}#{request})")
        end
      end

      # The gateway's request id, for support. Only a plain id is named; any other value is left out.
      def request_part(error)
        id = error['requestId']
        id.is_a?(String) && id.match?(REQUEST_ID_FORMAT) ? ", request #{id}" : ''
      end

      def escape(value)
        ERB::Util.url_encode(value.to_s)
      end
    end
  end
end
