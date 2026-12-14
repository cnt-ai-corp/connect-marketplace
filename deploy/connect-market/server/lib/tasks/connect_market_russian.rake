namespace :connect_market do
  desc 'Give the default store its Russian record names (DRY_RUN=1 changes nothing)'
  task russian_data: :environment do
    store = Spree::Store.default
    abort 'No default store to translate' if store.nil?

    dry_run = ENV['DRY_RUN'] == '1'
    service = ConnectMarket::RussianStoreData.new(store)
    changes = service.apply(dry_run: dry_run)

    changes.each { |change| puts "#{change[:model]} #{change[:id]} #{change[:column]}: #{change[:from]} → #{change[:to]}" }
    service.skipped.each { |skip| puts "SKIP #{skip[:model]} #{skip[:id]} #{skip[:column]}: #{skip[:reason]}" }

    if dry_run
      puts "DRY_RUN: #{changes.size} changes, nothing written"
    else
      puts "REVERT #{changes.to_json}"
    end
  rescue ConnectMarket::RussianStoreData::WrongLocale => e
    abort e.message
  end

  desc 'Undo connect_market:russian_data; CHANGES is the JSON from its REVERT line'
  task russian_data_revert: :environment do
    store = Spree::Store.default
    abort 'No default store to translate' if store.nil?

    raw = ENV['CHANGES'].to_s
    abort 'Set CHANGES to the JSON printed on the REVERT line' if raw.empty?

    changes = JSON.parse(raw, symbolize_names: true)
    abort 'CHANGES must be a JSON list' unless changes.is_a?(Array)

    service = ConnectMarket::RussianStoreData.new(store)
    reverted = service.revert(changes)

    reverted.each { |change| puts "#{change[:model]} #{change[:id]} #{change[:column]}: #{change[:from]} → #{change[:to]}" }
    service.skipped.each { |skip| puts "SKIP #{skip[:model]} #{skip[:id]} #{skip[:column]}: #{skip[:reason]}" }
    puts "Reverted #{reverted.size} changes"
  rescue JSON::ParserError
    abort 'CHANGES is not valid JSON'
  rescue ConnectMarket::RussianStoreData::WrongLocale => e
    abort e.message
  end
end
