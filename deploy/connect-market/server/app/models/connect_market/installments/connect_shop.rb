module ConnectMarket
  module Installments
    # Connects a seller's shop to the gateway through the gateway's own sign-in,
    # and disconnects it again. The browser only carries the state; the code
    # exchange and every decision happen here.
    class ConnectShop
      class NotConfigured < StandardError; end

      GATEWAY_TYPE = 'ConnectMarket::Installments::Gateway'.freeze
      Started = Data.define(:authorize_url, :state)

      def self.start(seller:, user:, platform: HttpClient.from_env)
        gateway = Spree::PaymentMethod.find_by(type: GATEWAY_TYPE)
        host = ENV['SPREE_HOST'].presence
        storefront = ENV['CONNECT_STOREFRONT_URL'].presence
        if platform.nil? || !Connection.encryption_ready? || gateway.nil? || host.nil? || storefront.nil?
          raise NotConfigured, 'installments are not configured'
        end

        state = SecureRandom.urlsafe_base64(48)
        verifier = SecureRandom.urlsafe_base64(48)
        challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
        request = ConnectionRequest.create!(
          seller:, user:, state_digest: ConnectionRequest.digest(state),
          code_verifier: verifier, expires_at: ConnectionRequest::TTL.from_now
        )

        reply = platform.start_request(
          redirectUri: redirect_uri, state:, codeChallenge: challenge, codeChallengeMethod: 'S256',
          returnUrls: return_urls(seller, storefront),
          webhookUrl: "https://#{host}/api/v3/webhooks/payments/#{gateway.prefixed_id}"
        )
        request.update!(request_id: reply.fetch('requestId'))
        Started.new(authorize_url: https_url(reply.fetch('authorizeUrl')), state:)
      rescue KeyError
        raise Client::Unavailable, 'installments gateway sent an unreadable request', cause: nil
      end

      # Returns :connected, or :failed for every reason the state, the code or the
      # person does not match. The request is marked used before the code is exchanged.
      def self.finish(state:, code:, request_id:, platform: HttpClient.from_env)
        request = ConnectionRequest.find_by(state_digest: ConnectionRequest.digest(state))
        return :failed unless request && platform && Connection.encryption_ready? && code.present?
        return :failed if request.expired? || request.used? || request.request_id.blank?
        return :failed unless ActiveSupport::SecurityUtils.secure_compare(request.request_id, request_id.to_s)
        return :failed unless may_change_profile?(request.user, request.seller)
        return :failed unless request.claim!

        reply = platform.exchange_code(
          requestId: request.request_id, code:, redirectUri: redirect_uri, codeVerifier: request.code_verifier
        )
        connect(request.seller, reply, platform)
      rescue Client::Error, KeyError, ActiveRecord::RecordInvalid
        :failed
      end

      # Revokes the shop's current connection. An order that is still open, or paid
      # and not yet handed over, keeps its keys: the seller is told to wait.
      def self.disconnect(seller:, platform: HttpClient.from_env)
        account = Account.find_by(seller:)
        connection = account&.current_connection
        if connection&.unfinished_operations?
          account.update!(enabled: false)
          return :unfinished
        end

        if connection
          raise NotConfigured, 'installments are not configured' if platform.nil?

          platform.revoke_connection(connection.connection_id)
          connection.update!(revoked_at: Time.current, api_key: nil, webhook_secret: nil)
        end
        account&.update!(current_connection: nil, status: 'none', enabled: false)
        :disconnected
      end

      def self.redirect_uri
        "https://#{ENV.fetch('SPREE_HOST')}/api/v3/seller/connect/installments/callback"
      end

      def self.connect(seller, reply, platform)
        merchant_id = reply.fetch('merchantId')
        connection = Connection.new(
          seller:, merchant_id:, connection_id: reply.fetch('connectionId'), mode: reply.fetch('mode'),
          api_key: reply.fetch('apiKey'), webhook_secret: reply.fetch('webhookSecret')
        )
        if Account.where(merchant_id:).where.not(seller:).exists?
          revoke_quietly(platform, connection.connection_id)
          return :failed
        end

        Connection.transaction do
          connection.save!
          account = Account.find_or_initialize_by(seller:)
          account.merchant_id = merchant_id
          # A suspension set by staff survives a reconnect.
          account.status = 'approved' unless account.status == 'suspended'
          account.enabled = false
          account.current_connection = connection
          account.save!
        end
        :connected
      rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
        revoke_quietly(platform, reply['connectionId'])
        :failed
      end

      def self.return_urls(seller, storefront)
        urls = ["#{storefront.chomp('/')}/api/installments/return"]
        site = ConnectMarket::SellerSite.for_seller(seller)
        urls.concat(site.urls.map { |url| "#{url}/installment/result" }) if site
        urls
      end

      def self.may_change_profile?(user, seller)
        return false if user.nil? || seller.nil? || (user.respond_to?(:deactivated?) && user.deactivated?)

        Spree.ability_class.new(user, store: seller.store, resource: seller).can?(:update, :seller_profile)
      end

      # A failed revoke leaves the connection live at the gateway. It is logged
      # by id only, never with its keys.
      def self.revoke_quietly(platform, connection_id)
        return if platform.nil? || connection_id.blank?

        platform.revoke_connection(connection_id)
      rescue Client::Error
        Rails.logger.error("[Installments] could not revoke connection #{connection_id}")
      end

      def self.https_url(value)
        uri = URI.parse(value.to_s)
        return value.to_s if uri.scheme == 'https' && uri.host.present?

        raise Client::Unavailable, 'installments gateway sent an unsafe address', cause: nil
      rescue URI::InvalidURIError
        raise Client::Unavailable, 'installments gateway sent an unsafe address', cause: nil
      end

      private_class_method :connect, :return_urls, :may_change_profile?, :revoke_quietly, :https_url, :redirect_uri
    end
  end
end
