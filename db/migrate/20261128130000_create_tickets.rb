class CreateTickets < ActiveRecord::Migration[8.1]
  def change
    create_table :tickets do |t|
      t.references :event, null: false, foreign_key: true, index: false
      t.references :user, null: true, foreign_key: true
      t.string :public_id, null: false
      t.string :code, null: false
      t.string :buyer_email, null: false
      t.string :channel, null: false
      t.string :status, null: false, default: "pending"
      t.integer :price_cents, null: false
      t.string :card_last4, null: false
      t.datetime :checked_in_at

      t.timestamps
    end
    add_index :tickets, :public_id, unique: true
    add_index :tickets, :code, unique: true
    add_index :tickets, %i[event_id status]
    add_check_constraint :tickets, "status IN ('pending', 'confirmed', 'declined', 'cancelled', 'refunded')",
                         name: "tickets_status_check"
    add_check_constraint :tickets, "channel IN ('storefront', 'partner')", name: "tickets_channel_check"
    add_check_constraint :tickets, "price_cents > 0", name: "tickets_price_cents_check"
  end
end
