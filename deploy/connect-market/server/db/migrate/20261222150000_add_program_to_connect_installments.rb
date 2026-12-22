class AddProgramToConnectInstallments < ActiveRecord::Migration[8.1]
  def change
    add_column :connect_installment_operations, :program, :string, null: true
  end
end
