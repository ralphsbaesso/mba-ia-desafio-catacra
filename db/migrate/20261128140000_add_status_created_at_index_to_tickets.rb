# The stale-pending sweep (Ticket.decline_stale_pending!) filters by status and created_at.
class AddStatusCreatedAtIndexToTickets < ActiveRecord::Migration[8.1]
  def change
    add_index :tickets, %i[status created_at]
  end
end
