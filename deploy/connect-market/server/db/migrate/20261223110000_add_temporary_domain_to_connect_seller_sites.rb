class AddTemporaryDomainToConnectSellerSites < ActiveRecord::Migration[8.1]
  def change
    add_column :connect_seller_sites, :temporary_domain, :string, null: true
    add_index :connect_seller_sites, :temporary_domain, unique: true
  end
end
