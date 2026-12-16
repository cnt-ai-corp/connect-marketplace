module ConnectMarket
  # The square mark, on a public address for app catalogues (RFC 9728
  # `logo_uri`-style cards). Served from the repository, not from user files.
  class BrandController < ActionController::API
    MARK = Rails.root.join('lib/connect_market/brand/mark.svg')

    def mark
      expires_in 1.day, public: true
      send_file MARK, type: 'image/svg+xml', disposition: 'inline'
    end
  end
end
