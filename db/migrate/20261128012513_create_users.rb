class CreateUsers < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :name, null: false
      t.string :email_address, null: false
      t.string :password_digest, null: false
      t.string :role, null: false, default: "participant"

      t.timestamps
    end
    add_index :users, :email_address, unique: true
    add_check_constraint :users, "role IN ('participant', 'organizer')", name: "users_role_check"
  end
end
