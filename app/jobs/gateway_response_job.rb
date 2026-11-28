# Delivers the simulated gateway answer for a ticket. Enqueued inside the
# purchase transaction (the queue lives in the same database), so a ticket and
# its job are committed together or not at all.
class GatewayResponseJob < ApplicationJob
  self.enqueue_after_transaction_commit = false

  RETRY_WAIT = 5.seconds
  RETRY_ATTEMPTS = 5
  # Each wait gets up to 15% of random jitter.
  RETRY_JITTER = 0.15

  # Fixed, short waits: every attempt ends long before Ticket.stale_pending_after,
  # so the stale-pending sweep never races a retry that could still succeed.
  retry_on StandardError, wait: RETRY_WAIT, attempts: RETRY_ATTEMPTS, jitter: RETRY_JITTER

  # Worst-case time from the first attempt to the last one.
  def self.max_retry_span
    RETRY_WAIT * (RETRY_ATTEMPTS - 1) * (1 + RETRY_JITTER)
  end

  def perform(ticket_id, approved)
    Ticket.find_by(id: ticket_id)&.apply_gateway_response!(approved)
  end
end
