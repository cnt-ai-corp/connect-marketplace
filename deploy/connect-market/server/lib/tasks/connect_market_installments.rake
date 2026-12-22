namespace :connect_market do
  namespace :installments do
    desc 'Set the installment code of a category: connect_market:installments:category[permalink,code]'
    task :category, %i[permalink code] => :environment do |_task, args|
      category = Spree::Category.find_by!(permalink: args[:permalink])
      record = ConnectMarket::Installments::CategoryCode.find_or_initialize_by(category:)
      record.update!(code: args[:code])
      puts "#{category.permalink} → #{record.code}"
    end

    desc 'Set a seller installment account: connect_market:installments:account[seller_id,merchant_id,status]'
    task :account, %i[seller_id merchant_id status] => :environment do |_task, args|
      seller = Spree::Seller.find(args[:seller_id])
      account = ConnectMarket::Installments::Account.find_or_initialize_by(seller:)
      account.update!(merchant_id: args[:merchant_id], status: args[:status])
      puts "#{seller.name}: #{account.status}"
    end
  end
end
