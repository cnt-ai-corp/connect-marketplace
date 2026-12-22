class CreateConnectOrderNotices < ActiveRecord::Migration[8.1]
  def change
    create_table :connect_order_notice_chats do |t|
      t.references :store, null: false, foreign_key: { to_table: :spree_stores },
                           index: { name: 'index_order_notice_chats_on_store_id' }
      t.string :chat_id
      t.string :title
      t.string :link_code_digest
      t.datetime :link_expires_at
      t.datetime :linked_at
      t.datetime :revoked_at
      t.timestamps
    end
    add_index :connect_order_notice_chats, :link_code_digest, unique: true,
                                                              name: 'index_order_notice_chats_on_link_code_digest'

    create_table :connect_order_notices do |t|
      t.references :order, null: false, foreign_key: { to_table: :spree_orders },
                           index: { name: 'index_order_notices_on_order_id' }
      t.references :chat, null: false, foreign_key: { to_table: :connect_order_notice_chats },
                           index: { name: 'index_order_notices_on_chat_id' }
      t.datetime :sent_at
      t.datetime :failed_at
      t.timestamps
    end
    add_index :connect_order_notices, %i[order_id chat_id], unique: true,
                                                            name: 'index_order_notices_on_order_and_chat'
  end
end
