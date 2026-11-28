class CreateEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :events do |t|
      t.references :organizer, null: false, foreign_key: { to_table: :users }
      t.string :public_id, null: false
      t.string :name, null: false
      t.datetime :starts_at, null: false
      t.string :venue, null: false
      t.integer :capacity, null: false
      t.integer :price_cents, null: false
      t.string :status, null: false, default: "draft"
      t.datetime :published_at
      t.datetime :cancelled_at

      t.timestamps
    end
    add_index :events, :public_id, unique: true
    add_index :events, %i[status starts_at]
    add_check_constraint :events, "capacity >= 1", name: "events_capacity_check"
    add_check_constraint :events, "price_cents > 0", name: "events_price_cents_check"
    add_check_constraint :events, "status IN ('draft', 'published', 'cancelled')", name: "events_status_check"
  end
end
