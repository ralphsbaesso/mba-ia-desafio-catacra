module Tickets
  # Recurring (config/recurring.yml, every minute): no ticket stays pending
  # forever. Declines pending tickets older than Ticket.stale_pending_after,
  # which frees their seats.
  class DeclineStalePendingJob < ApplicationJob
    def perform
      Ticket.decline_stale_pending!
    end
  end
end
