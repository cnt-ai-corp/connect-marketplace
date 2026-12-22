require 'rails_helper'

RSpec.describe 'script/seed_movlaev.rb' do
  let(:script_path) { Rails.root.join('script/seed_movlaev.rb').to_s }
  let(:photo_base) { 'https://photos.example.test' }
  let(:photo_bytes) { "RIFF\x00\x00\x00\x00WEBPVP8 ".b }
  let(:seed_data) { JSON.parse(File.read(Rails.root.join('script/seed_movlaev.json'))) }
  let(:expected_variants) { seed_data.sum { |product| product['colors'].size * product['sizes'].size } }

  before do
    Spree::Store.default || create(:store, default: true)
    stub_request(:get, %r{\Ahttps://photos\.example\.test/photos/.+\.webp\z})
      .to_return(status: 200, body: photo_bytes, headers: { 'Content-Type' => 'image/webp' })
  end

  # The script runs on load, so each run gets its own ENV and a fresh class.
  def run_script(env)
    Object.send(:remove_const, :SeedMovlaev) if Object.const_defined?(:SeedMovlaev)
    stub_const('ENV', ENV.to_h.merge('APPLY' => nil, 'PHOTOS_BASE_URL' => nil).merge(env))
    original_stdout = $stdout
    $stdout = StringIO.new
    load script_path
    $stdout.string
  ensure
    $stdout = original_stdout
  end

  def apply_run
    run_script('APPLY' => '1', 'PHOTOS_BASE_URL' => photo_base)
  end

  def snapshot
    [Spree::Seller.count, Spree::Product.count, Spree::Variant.count, Spree::Media.count,
     Spree::ApiKey.count, Spree::Category.count, Spree::OptionValue.count, Spree::OptionType.count]
  end

  it 'creates the seller with 20 active products, each on the site channel and in a section' do
    output = apply_run

    seller = Spree::Seller.find_by!(slug: 'movlaev')
    site = ConnectMarket::SellerSite.for_seller(seller)
    products = Spree::Product.where(seller: seller)

    expect(output).to include('SEED mode=apply')
    expect(products.count).to eq 20
    expect(products.pluck(:status).uniq).to eq ['active']
    expect(products.all? { |product| product.categories.count == 1 }).to be true
    expect(products.all? { |product| product.variants.all? { |variant| variant.prices.any? } }).to be true
    expect(Spree::Variant.where(product_id: products.ids).count).to eq expected_variants
    expect(Spree::ProductPublication.where(product_id: products.ids, channel_id: site.channel_id).count).to eq 20
    expect(Spree::ProductPublication.where(product_id: products.ids).where.not(channel_id: site.channel_id)).to be_empty
  end

  it 'sets a stock of 5 for available sizes and 0 without backorders for unavailable ones' do
    apply_run

    unavailable = Spree::Variant.find_by!(sku: 'MVL-001-BLACK-XL')
    available = Spree::Variant.find_by!(sku: 'MVL-001-BLACK-L')

    expect(unavailable.stock_levels.first.count_on_hand).to eq 0
    expect(unavailable.stock_levels.first.backorderable).to be false
    expect(available.stock_levels.first.count_on_hand).to eq 5
  end

  it 'attaches one photo with the sample alt text to each product' do
    apply_run

    products = Spree::Product.where(seller: Spree::Seller.find_by!(slug: 'movlaev'))
    expect(products.all? { |product| product.media.count == 1 }).to be true
    expect(products.first.media.first.alt).to eq 'Фото для примера'
    expect(a_request(:get, %r{/photos/.+\.webp\z})).to have_been_made.times(20)
  end

  it 'fetches a photo that failed on the first run on the second run, without touching the others' do
    # WebMock uses the most recently declared stub, so this one overrides the success stub from `before`.
    stub_request(:get, "#{photo_base}/photos/puffer.webp").to_return(status: 500)
    output = apply_run

    expect(output).to include('SEED photo failed slug=puhovik-korotkiy')
    expect(output).to include('SEED photos attached=19 failed=1')
    seller = Spree::Seller.find_by!(slug: 'movlaev')
    expect(Spree::Product.find_by!(seller: seller, slug: 'puhovik-korotkiy').media.count).to eq 0

    stub_request(:get, "#{photo_base}/photos/puffer.webp").to_return(status: 200, body: photo_bytes)
    products_before = Spree::Product.count
    variants_before = Spree::Variant.count
    output = apply_run

    expect(output).to include('SEED products created=0 skipped=20')
    expect(output).to include('SEED photos attached=1 failed=0')
    expect(Spree::Product.count).to eq products_before
    expect(Spree::Variant.count).to eq variants_before
    expect(Spree::Media.count).to eq 20
    expect(Spree::Product.where(seller: seller).map { |product| product.media.count }.uniq).to eq [1]
  end

  it 'creates nothing on a second run' do
    apply_run
    before = snapshot

    output = apply_run

    expect(snapshot).to eq before
    expect(output).to include('SEED products created=0 skipped=20')
  end

  it 'keeps the owner edits of a section and the site title on a second run' do
    apply_run
    seller = Spree::Seller.find_by!(slug: 'movlaev')
    site = ConnectMarket::SellerSite.for_seller(seller)
    knit = site.sections.detect { |section| section.permalink.split('/').last == 'knit' }
    ConnectMarket::SellerSites::SaveSection.call(site: site, section: knit, name: 'Свитера', slug: 'knit')
    site.update!(settings: site.settings.merge('title' => 'Моя лавка'))
    before = snapshot

    output = apply_run

    expect(output).to include('SEED products created=0 skipped=20')
    expect(snapshot).to eq before
    expect(knit.reload.name).to eq 'Свитера'
    expect(site.reload.settings['title']).to eq 'Моя лавка'
  end

  it 'rolls back and downloads nothing without APPLY' do
    before = snapshot

    output = run_script('PHOTOS_BASE_URL' => photo_base)

    expect(output).to include('SEED mode=dry-run')
    expect(snapshot).to eq before
    expect(a_request(:get, %r{/photos/})).not_to have_been_made
  end

  it 'prints only lines that start with SEED' do
    output = apply_run

    expect(output.lines).to all(start_with('SEED '))
  end
end
