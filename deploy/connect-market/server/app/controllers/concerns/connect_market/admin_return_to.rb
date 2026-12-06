require 'uri'

module ConnectMarket
  # Keeps an MCP consent request alive across the Connect ID sign-in.
  #
  # The authorize endpoint remembers the dashboard consent URL in a short
  # signed cookie. After a successful Connect ID callback the browser goes
  # back to that URL instead of the plain dashboard. Only dashboard consent
  # URLs on our own host are ever used.
  module AdminReturnTo
    COOKIE = :cm_admin_return_to

    module AuthorizeRemembersConsent
      def new
        remember_admin_consent if admin_resource_requested?
        super
      end

      private

      # Only staff consent returns to the dashboard: a buyer or seller
      # authorize request must never land a signed-in staff member there.
      # A request naming no resource is the upstream default, which is staff.
      def admin_resource_requested?
        expected = Spree::Api::Oauth.resources[:admin]
        return false if expected.blank?

        requested = params[:resource].to_s.split
        return true if requested.empty?

        requested.all? do |indicator|
          URI.parse(indicator).path == expected
        rescue URI::InvalidURIError
          false
        end
      end

      def remember_admin_consent
        cookies.signed[COOKIE] = {
          value: consent_url,
          expires: 10.minutes.from_now,
          path: '/',
          httponly: true,
          secure: request.ssl?,
          same_site: :lax
        }
      end
    end

    module CallbackReturnsToConsent
      private

      def redirect_to_dashboard(error: nil)
        target = cookies.signed[COOKIE]
        cookies.delete(COOKIE, path: '/')

        if error.nil? && safe_return_to?(target)
          redirect_to target, allow_other_host: true
          return
        end

        super
      end

      def safe_return_to?(target)
        return false unless target.is_a?(String)

        uri = URI.parse(target)
        dashboard = URI.parse(dashboard_url)

        (uri.scheme.nil? || %w[http https].include?(uri.scheme)) &&
          (uri.host.nil? || uri.host == dashboard.host) &&
          uri.path.to_s.start_with?(dashboard.path.presence || '/') &&
          uri.path.to_s.include?('/oauth/authorize')
      rescue URI::InvalidURIError
        false
      end
    end
  end
end
