# Заводит продавца MOVLAEV: сайт, разделы, тип «Одежда», опции и 20 тестовых товаров.
#
# Запуск из папки server/:
#   PHOTOS_BASE_URL=<адрес с папкой photos> APPLY=1 bin/rails runner script/seed_movlaev.rb
# Без APPLY всё выполняется и откатывается, фото не скачиваются. Повторный запуск
# ничего не создаёт: записи ищутся по имени, slug и SKU. Строки вывода начинаются с SEED.

require 'json'
require 'net/http'
require 'stringio'

class SeedMovlaev
  SELLER_NAME = 'MOVLAEV'.freeze
  SELLER_SLUG = 'movlaev'.freeze
  SITE_DOMAIN = 'movlaev.ru'.freeze
  SITE_CODE = 'movlaev'.freeze
  SITE_TITLE = 'MOVLAEV — мужская одежда'.freeze
  API_KEY_NAME = 'MOVLAEV site'.freeze
  PRODUCT_TYPE_NAME = 'Одежда'.freeze
  CURRENCY = 'RUB'.freeze
  STOCK_COUNT = 5
  PHOTO_ALT = 'Фото для примера'.freeze
  PHOTO_MAX_BYTES = 10 * 1024 * 1024

  SECTIONS = [
    { name: 'Куртки', slug: 'jackets', description: 'Кожа, деним, пух и флис.' },
    { name: 'Костюмы и пиджаки', slug: 'suits', description: 'Костюмы и пиджаки на каждый день и на важные случаи.' },
    { name: 'Рубашки', slug: 'shirts', description: 'Офисные и повседневные рубашки.' },
    { name: 'Трикотаж и толстовки', slug: 'knit', description: 'Свитеры, джемперы и худи.' },
    { name: 'Футболки', slug: 'tshirts', description: 'Базовые футболки из плотного хлопка.' }
  ].freeze

  SIZES = [
    'XS', 'S', 'M', 'L', 'XL', '2XL', '3XL', '4XL',
    '46', '48', '50', '52', '54', '56', '58', '60',
    '39', '40', '41', '42', '43', '44', '45',
    'ONE SIZE'
  ].freeze

  # Slug is the option value name (Latin); the label is what the shop shows.
  COLORS = {
    'black' => ['Чёрный', '#111111'],
    'white' => ['Белый', '#ffffff'],
    'grey' => ['Серый', '#8a8a85'],
    'dark-grey' => ['Тёмно-серый', '#4a4a47'],
    'beige' => ['Бежевый', '#c8b89a'],
    'brown' => ['Коричневый', '#6b4a2f'],
    'blue' => ['Синий', '#2b4a7a'],
    'navy' => ['Тёмно-синий', '#1b2538'],
    'light-blue' => ['Голубой', '#b9d3e6'],
    'green' => ['Зелёный', '#2f5d3a'],
    'khaki' => ['Хаки', '#8a8a5c'],
    'olive' => ['Оливковый', '#5b6446'],
    'red' => ['Красный', '#b3261e'],
    'burgundy' => ['Бордовый', '#6d1f2b'],
    'yellow' => ['Жёлтый', '#e8c547'],
    'orange' => ['Оранжевый', '#e07b39'],
    'pink' => ['Розовый', '#e8a0b4'],
    'purple' => ['Фиолетовый', '#6a4c93']
  }.freeze

  COLOR_SLUG_BY_LABEL = COLORS.to_h { |slug, (label, _code)| [label, slug] }.freeze

  def initialize(photos_base_url:, json_path:, apply:)
    @photos_base_url = photos_base_url
    @products_data = JSON.parse(File.read(json_path))
    @apply = apply
    @counts = Hash.new(0)
  end

  def run
    raise 'PHOTOS_BASE_URL is required when APPLY=1.' if @apply && @photos_base_url.to_s.empty?

    @store = Spree::Store.default || Spree::Store.first
    raise 'No store found — run db:seed first.' if @store.nil?

    Spree::Events.disable do
      # A savepoint, so the rollback still works when the script runs inside another transaction (specs).
      ActiveRecord::Base.transaction(requires_new: true) do
        seed
        raise ActiveRecord::Rollback unless @apply
      end
    end

    attach_photos if @apply
    report
  end

  private

  def seed
    @seller = ensure_approved(ensure_seller)
    @stock_location = @seller.stock_locations.first || raise('Seller has no stock location.')
    ensure_site
    ensure_sections
    ensure_api_key
    ensure_option_types
    @product_type = ensure_product_type
    @products_data.each_with_index { |data, index| seed_product(data, index + 1) }
  end

  def ensure_seller
    existing = Spree::Seller.find_by(store: @store, slug: SELLER_SLUG)
    return existing if existing

    result = Spree.seller_create_workflow.call(store: @store, attributes: { name: SELLER_NAME, slug: SELLER_SLUG })
    raise "Could not create the seller: #{result.error}" unless result.success?

    @counts[:seller_created] += 1
    result.value
  end

  # The operator admits the seller without the checklist: a shop owned by staff, not an applicant.
  def ensure_approved(seller)
    return seller if seller.approved?

    result = Spree.seller_approve_workflow.call(seller: seller, override_requirements: true)
    raise "Could not approve the seller: #{result.error}" unless result.success?

    result.value
  end

  def ensure_site
    @site = ConnectMarket::SellerSites::Provision.call(seller: @seller, domain: SITE_DOMAIN, code: SITE_CODE)
    return if @site.settings.key?('title')

    @site.update!(settings: @site.settings.merge('title' => SITE_TITLE))
  end

  # Sections are found by address, so a renamed section is still the same one on the next run.
  def ensure_sections
    @sections = SECTIONS.map do |data|
      existing = section_by_slug(data[:slug])
      next existing if existing

      @counts[:sections_created] += 1
      ConnectMarket::SellerSites::SaveSection.call(site: @site, name: data[:name], slug: data[:slug], description: data[:description])
    end
  end

  def section_by_slug(slug)
    @site.sections.detect { |section| section.permalink.to_s.split('/').last == slug }
  end

  # The key's token is never printed.
  def ensure_api_key
    exists = Spree::ApiKey.publishable.where(channel: @site.channel, name: API_KEY_NAME, revoked_at: nil).exists?
    return @counts[:api_key_exists] += 1 if exists

    Spree::ApiKey.create!(store: @store, channel: @site.channel, name: API_KEY_NAME, key_type: 'publishable')
    @counts[:api_key_created] += 1
  end

  def ensure_option_types
    @size_type = ensure_option_type('size', 'Размер', 'buttons')
    @color_type = ensure_option_type('color', 'Цвет', 'color_swatch')

    (SIZES | @products_data.flat_map { |data| data['sizes'] }).uniq.each do |size|
      ensure_option_value(@size_type, size, size)
    end
    COLORS.each { |slug, (label, code)| ensure_option_value(@color_type, slug, label, code) }
  end

  def ensure_option_type(name, label, kind)
    Spree::OptionType.for_store(@store).find_or_create_by!(name: name) do |option_type|
      option_type.label = label
      option_type.kind = kind
      option_type.store = @store
    end
  end

  # The name is the parameterized value, which is how the variant writer finds it.
  def ensure_option_value(option_type, value, label, color_code = nil)
    option_type.option_values.find_or_create_by!(name: value.parameterize) do |option_value|
      option_value.label = label
      option_value.color_code = color_code
    end
  end

  def ensure_product_type
    product_type = Spree::ProductType.find_or_create_by!(store: @store, name: PRODUCT_TYPE_NAME)
    [@size_type, @color_type].each do |option_type|
      product_type.option_types << option_type unless product_type.option_types.include?(option_type)
    end
    product_type
  end

  def seed_product(data, number)
    if Spree::Product.find_by(seller: @seller, slug: data['slug'])
      @counts[:products_skipped] += 1
      return
    end

    slug = SECTIONS.find { |candidate| candidate[:name] == data['type'] }&.fetch(:slug)
    section = slug && section_by_slug(slug)
    raise "No section for #{data['type']}." unless section
    result = Spree.product_create_workflow.call(
      store: @store,
      attributes: {
        name: data['name'], slug: data['slug'], description: data['description'],
        seller: @seller, product_type: @product_type, variants: variant_attributes(data, number)
      }
    )
    raise "Could not create #{data['slug']}: #{result.error}" unless result.success?

    product = result.value
    product.categories << section
    proposal = Spree.product_propose_workflow.call(product: product)
    raise "Could not propose #{data['slug']}: #{proposal.error}" unless proposal.success?

    product.reload
    raise "#{data['slug']} is #{product.status}, expected active." unless product.active?

    @counts[:products_created] += 1
    @counts[:variants] += product.variants.count
  end

  def variant_attributes(data, number)
    code = format('%03d', number)
    unavailable = Array(data['unavailable_sizes'])

    data['colors'].product(data['sizes']).map do |color, size|
      color_slug = COLOR_SLUG_BY_LABEL.fetch(color['name']) { raise "Unknown colour #{color['name']}." }
      {
        sku: "MVL-#{code}-#{color_slug.upcase}-#{size.parameterize.upcase}",
        options: [
          { name: 'size', value: size, position: 1 },
          { name: 'color', value: color_slug, position: 2 }
        ],
        prices: [{ currency: CURRENCY, amount: BigDecimal(data['price']) }],
        stock_levels: [{
          stock_location_id: @stock_location.prefixed_id,
          count_on_hand: unavailable.include?(size) ? 0 : STOCK_COUNT,
          backorderable: false
        }]
      }
    end
  end

  # Every product in the JSON, not only the ones this run created: a failed download is retried on the next run.
  # After the commit, so a slow or failing download never holds the transaction open.
  def attach_photos
    @products_data.each do |data|
      product = Spree::Product.find_by(seller: @seller, slug: data['slug'])
      next if product.nil? || product.media.exists?

      begin
        asset = product.media.build(alt: PHOTO_ALT, focal_point: { x: data['focal'][0], y: data['focal'][1] })
        asset.attachment.attach(io: StringIO.new(download_photo(data['photo'])), filename: "#{data['photo']}.webp", content_type: 'image/webp')
        asset.save!
        @counts[:photos_attached] += 1
      rescue StandardError => e
        @counts[:photos_failed] += 1
        puts "SEED photo failed slug=#{data['slug']}: #{e.message}"
      end
    end
  end

  def download_photo(name)
    uri = URI("#{@photos_base_url.chomp('/')}/photos/#{name}.webp")
    raise "Photo address must be http or https." unless %w[http https].include?(uri.scheme)

    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https', open_timeout: 10, read_timeout: 30) do |http|
      http.request(Net::HTTP::Get.new(uri))
    end
    raise "HTTP #{response.code} for #{name}.webp." unless response.is_a?(Net::HTTPSuccess)
    raise "#{name}.webp is larger than #{PHOTO_MAX_BYTES} bytes." if response.body.bytesize > PHOTO_MAX_BYTES

    response.body
  end

  def report
    puts "SEED mode=#{@apply ? 'apply' : 'dry-run (rolled back)'}"
    puts "SEED seller=#{@seller.prefixed_id} status=#{@seller.status}"
    puts "SEED sections=#{@sections.size} created=#{@counts[:sections_created]}"
    puts "SEED products created=#{@counts[:products_created]} skipped=#{@counts[:products_skipped]}"
    puts "SEED variants created=#{@counts[:variants]}"
    puts "SEED photos attached=#{@counts[:photos_attached]} failed=#{@counts[:photos_failed]}"
    puts "SEED api_key #{@counts[:api_key_created].positive? ? 'created' : 'exists'}"
  end
end

SeedMovlaev.new(
  photos_base_url: ENV.fetch('PHOTOS_BASE_URL', ''),
  json_path: ENV.fetch('SEED_JSON', File.join(__dir__, 'seed_movlaev.json')),
  apply: ENV['APPLY'] == '1'
).run
