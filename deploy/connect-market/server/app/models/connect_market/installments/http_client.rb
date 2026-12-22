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
      DEFAULT_PROGRAM = 'bnpl'.freeze
      STATE_MAP = {
        'open' => 'open', 'processing' => 'signed', 'completed' => 'completed',
        'canceling' => 'canceling', 'canceled' => 'canceled', 'expired' => 'expired'
      }.freeze
      CANCEL_REFUSED_CODES = %w[already_fulfilled not_cancelable].freeze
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

        data = gateway_call(:post, '/v1/merchant/orders', bearer(connection), idempotency_key:, body: {
          program: request[:program] || DEFAULT_PROGRAM,
          currency: request.fetch(:currency),
          items: request.fetch(:items).map { |item| item_payload(item) },
          shippingAmount: request.fetch(:shipping_minor),
          discountAmount: request.fetch(:discount_minor),
          merchantReference: request.fetch(:order_reference),
          returnUrl: request.fetch(:return_url)
        })
        operation_from(data)
      end

      def fetch(operation_id)
        data = gateway_call(:get, order_path(operation_id), bearer(operation_connection(operation_id)))
        operation_from(data)
      end

      def cancel(operation_id, idempotency_key:)
        status, data = exchange(:post, "#{order_path(operation_id)}/cancel", bearer(operation_connection(operation_id)),
                                idempotency_key:, body: {})
        return :refused if status == 409 && CANCEL_REFUSED_CODES.include?(error_code(data))
        return :pending if status == 202
        return (data.is_a?(Hash) && data['status'] == 'canceled' ? :canceled : :pending) if status.between?(200, 299)

        raise refusal(status, data)
      end

      def fulfill(operation_id, idempotency_key:)
        status, data = exchange(:post, "#{order_path(operation_id)}/fulfill", bearer(operation_connection(operation_id)),
                                idempotency_key:, body: {})
        return :accepted if status.between?(200, 299)
        return :refused if status == 409 && error_code(data) == 'invalid_state'

        raise refusal(status, data)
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
          cancelable: cancelable['allowed'] == true, reason: cancelable['reason']
        )
      rescue KeyError, ArgumentError, TypeError
        raise Client::Unavailable, 'installments gateway sent an unreadable order', cause: nil
      end

      def gateway_call(method, path, auth, body: nil, idempotency_key: nil)
        status, data = exchange(method, path, auth, body:, idempotency_key:)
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
      def exchange(method, path, auth, body: nil, idempotency_key: nil)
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
        http.read_timeout = READ_TIMEOUT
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
        if status == 429 || status >= 500 || status.between?(300, 399) || error['retryable'] == true
          Client::Unavailable.new("installments gateway unavailable (#{status} #{code})")
        else
          Client::Refused.new("installments gateway refused (#{status} #{code})")
        end
      end

      def escape(value)
        ERB::Util.url_encode(value.to_s)
      end
    end
  end
end
