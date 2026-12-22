class CreateConnectSellerSites < ActiveRecord::Migration[8.1]
  def change
    create_table :connect_seller_sites do |t|
      t.references :seller, null: false, foreign_key: { to_table: :spree_sellers }, index: { unique: true }
      t.references :channel, null: false, foreign_key: { to_table: :spree_channels }, index: { unique: true }
      t.references :root_category, null: false, foreign_key: { to_table: :spree_categories }, index: { unique: true }
      t.string :domain, null: false
      t.boolean :active, null: false, default: true
      t.boolean :marketplace_auto_publish, null: false, default: false
      t.jsonb :settings, null: false, default: {}
      t.timestamps
    end
    add_index :connect_seller_sites, :domain, unique: true
  end
end
