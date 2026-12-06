namespace :connect_market do
  desc 'Apply the Connect Market brand to the default store (name, SEO, logos)'
  task brand: :environment do
    store = Spree::Store.default
    abort 'No default store to brand' if store.nil?

    brand_dir = Rails.root.join('lib/connect_market/brand')
    store.update!(
      name: 'Connect Market',
      seo_title: 'Connect Market',
      meta_description: 'Connect Market — маркетплейс товаров от проверенных продавцов.'
    )

    logo_path = brand_dir.join('logo-dark-text.png')
    %i[logo mailer_logo].each do |attachment|
      next unless store.respond_to?(attachment)

      File.open(logo_path) do |io|
        store.public_send(attachment).attach(io: io, filename: 'logo-dark-text.png', content_type: 'image/png')
      end
    end

    puts "Branded store #{store.prefixed_id}"
  end
end
