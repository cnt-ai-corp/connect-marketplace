class CreateConnectInstallments < ActiveRecord::Migration[8.1]
  def change
    create_table :connect_installment_accounts do |t|
      t.references :seller, null: false, foreign_key: { to_table: :spree_sellers }, index: { unique: true }
      t.string :merchant_id
      t.string :status, null: false, default: 'none'
      t.boolean :enabled, null: false, default: false
      t.timestamps
    end
    add_index :connect_installment_accounts, :merchant_id, unique: true

    create_table :connect_installment_categories do |t|
      t.references :category, null: false, foreign_key: { to_table: :spree_categories }, index: { unique: true }
      t.string :code, null: false
      t.timestamps
    end

    create_table :connect_installment_operations do |t|
      t.references :payment_session, foreign_key: { to_table: :spree_payment_sessions, on_delete: :nullify },
                                     index: { unique: true }
      t.bigint :seller_id, null: false
      t.string :operation_id, null: false
      t.string :fingerprint, null: false
      t.string :state, null: false, default: 'open'
      t.datetime :last_checked_at
      t.datetime :cancel_requested_at
      t.datetime :handed_over_at
      t.datetime :handover_confirmed_at
      t.datetime :blocked_at
      t.string :attention
      t.timestamps
    end
    add_index :connect_installment_operations, :operation_id, unique: true

    create_table :connect_installment_requests do |t|
      t.references :seller_site, null: false, foreign_key: { to_table: :connect_seller_sites }, index: false
      t.string :key, null: false
      t.string :token, null: false
      t.references :order, index: true
      t.references :connect_installment_operation, index: { name: 'index_installment_requests_on_operation_id' }
      t.boolean :test_buyer, null: false, default: false
      t.timestamps
    end
    add_index :connect_installment_requests, %i[seller_site_id key], unique: true
    add_index :connect_installment_requests, :token, unique: true
  end
end
