# Delivers the simulated gateway answer for a ticket. Enqueued inside the
# purchase transaction (the queue lives in the same database), so a ticket and
# its job are committed together or not at all.
class GatewayResponseJob < ApplicationJob
  self.enqueue_after_transaction_commit = false

  retry_on StandardError, attempts: 5

  def perform(ticket_id, approved)
    Ticket.find_by(id: ticket_id)&.apply_gateway_response!(approved)
  end
end
