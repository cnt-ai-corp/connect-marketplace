class AddDownPaymentToConnectInstallments < ActiveRecord::Migration[8.1]
  def change
    add_column :connect_installment_operations, :down_payment_minor, :bigint, null: true
    add_column :connect_installment_operations, :down_payment_state, :string, null: true
    add_column :connect_installment_operations, :down_payment_expires_at, :datetime, null: true
    add_column :connect_installment_operations, :down_payment_claimed_at, :datetime, null: true
    add_column :connect_installment_operations, :down_payment_seller_url, :string, null: true
  end
end
