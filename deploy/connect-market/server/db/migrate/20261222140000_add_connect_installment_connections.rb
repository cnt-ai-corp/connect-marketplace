class AddConnectInstallmentConnections < ActiveRecord::Migration[8.1]
  def change
    create_table :connect_installment_connections do |t|
      t.references :seller, null: false, foreign_key: { to_table: :spree_sellers }
      t.string :connection_id, null: false
      t.string :merchant_id, null: false
      t.string :mode, null: false, default: 'test'
      t.text :api_key
      t.text :webhook_secret
      t.datetime :revoked_at
      t.timestamps
    end
    add_index :connect_installment_connections, :connection_id, unique: true

    create_table :connect_installment_connection_requests do |t|
      t.references :seller, null: false, foreign_key: { to_table: :spree_sellers }
      t.references :user, null: false, foreign_key: { to_table: :spree_admin_users }
      t.string :request_id
      t.string :state_digest, null: false
      t.text :code_verifier, null: false
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.timestamps
    end
    add_index :connect_installment_connection_requests, :request_id, unique: true
    add_index :connect_installment_connection_requests, :state_digest, unique: true

    add_reference :connect_installment_accounts, :current_connection,
                  foreign_key: { to_table: :connect_installment_connections }
    add_reference :connect_installment_operations, :installment_connection,
                  foreign_key: { to_table: :connect_installment_connections },
                  index: { name: 'index_installment_operations_on_connection_id' }
  end
end
