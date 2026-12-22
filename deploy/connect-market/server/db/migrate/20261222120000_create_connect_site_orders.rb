class CreateConnectSiteOrders < ActiveRecord::Migration[8.1]
  def change
    create_table :connect_site_orders do |t|
      t.references :seller_site, null: false, foreign_key: { to_table: :connect_seller_sites }, index: false
      t.string :reference, null: false
      t.references :order, index: true
      t.string :messenger, null: false
      t.timestamps
    end
    add_index :connect_site_orders, %i[seller_site_id reference], unique: true
  end
end
