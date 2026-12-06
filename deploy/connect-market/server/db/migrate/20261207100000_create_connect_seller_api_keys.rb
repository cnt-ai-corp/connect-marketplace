class CreateConnectSellerApiKeys < ActiveRecord::Migration[8.1]
  def change
    create_table :connect_seller_api_keys do |t|
      t.references :seller, null: false, foreign_key: { to_table: :spree_sellers }
      t.references :user, null: false, foreign_key: { to_table: :spree_admin_users }
      t.string :name, null: false
      t.string :token_prefix, null: false
      t.string :token_digest, null: false
      t.jsonb :scopes, null: false, default: []
      t.datetime :last_used_at
      t.datetime :expires_at
      t.datetime :revoked_at
      t.references :revoked_by, foreign_key: { to_table: :spree_admin_users }
      t.timestamps
    end
    add_index :connect_seller_api_keys, :token_digest, unique: true
  end
end
