module ConnectMarket
  # Lets a shopper see and revoke the AI apps they approved. The shopper's own
  # session is required, so a buyer OAuth token (an AI app) can never list or
  # revoke connections, not even its own.
  class BuyerAgentAppsController < Spree::Api::V3::Store::BaseController
    prepend_before_action :disable_caching
    before_action :refuse_buyer_tokens!
    before_action :require_signed_in_customer!

    def index
      now = Time.current
      live = customer_buyer_tokens.select { |token| live_token?(token, now) }
      applications = current_store.oauth_applications.where(id: live.map(&:application_id).uniq).index_by(&:id)

      rows = live.group_by(&:application_id).filter_map do |application_id, tokens|
        application = applications[application_id]
        next unless application

        { application: application, tokens: tokens }
      end

      data = rows.sort_by { |row| row[:tokens].map(&:created_at).min }.reverse.map do |row|
        {
          id: row[:application].prefixed_id,
          name: row[:application].name,
          scopes: [ConnectMarket::StoreBuyerTokenAuthentication::SCOPE],
          connected_at: row[:tokens].map(&:created_at).min&.utc&.iso8601,
          last_used_at: row[:tokens].map(&:created_at).max&.utc&.iso8601
        }
      end

      render json: { data: data }
    end

    def destroy
      application = current_store.oauth_applications.find_by_prefix_id(params[:id])
      tokens = application ? customer_buyer_tokens.select { |token| token.application_id == application.id } : []
      return render_not_found if tokens.empty?

      now = Time.current
      Spree::OauthAccessToken.transaction do
        Spree::OauthAccessToken.where(id: tokens.map(&:id)).update_all(revoked_at: now)
        Spree::OauthAccessGrant.where(application: application, resource_owner_type: owner_type,
                                      resource_owner_id: current_user.id, revoked_at: nil)
                               .update_all(revoked_at: now)
      end

      head :no_content
    end

    private

    def disable_caching
      response.headers['Cache-Control'] = 'private, no-store'
    end

    # A buyer OAuth token is answered with 403 here; authentication has already
    # turned it into the customer who approved it, so the refusal must come first.
    def refuse_buyer_tokens!
      return unless buyer_oauth_token

      render_error(code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:access_denied],
                   message: I18n.t('connect_market.errors.store_buyer_tokens.refused'),
                   status: :forbidden)
    end

    # A publishable key alone shows no connections: the list belongs to a person,
    # so the session must be a customer's JWT.
    def require_signed_in_customer!
      return if current_user.is_a?(Spree.customer_class)

      render_error(
        code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:authentication_required],
        message: I18n.t('connect_market.errors.buyer_agent_apps.sign_in_required'),
        status: :unauthorized
      )
    end

    def render_not_found
      render_error(
        code: Spree::Api::V3::ErrorHandler::ERROR_CODES[:record_not_found],
        message: I18n.t('connect_market.errors.buyer_agent_apps.not_found'),
        status: :not_found
      )
    end

    def owner_type
      current_user.class.polymorphic_name
    end

    # Buyer-resource tokens of this customer in this store. Tokens of other
    # customers, other resources and other stores never reach this list.
    def customer_buyer_tokens
      Spree::OauthAccessToken
        .where(resource_owner_type: owner_type, resource_owner_id: current_user.id,
               application_id: current_store.oauth_applications.select(:id))
        .to_a
        .select { |token| store_resource?(token) }
    end

    # Not revoked, and either not expired or still holding a live refresh token:
    # a client whose access has lapsed can still mint a new one, so it stays listed.
    def live_token?(token, now)
      return false if token.revoked_at

      unexpired = token.expires_in.nil? || token.created_at + token.expires_in.seconds > now
      unexpired || token.refresh_token.present?
    end
  end
end
