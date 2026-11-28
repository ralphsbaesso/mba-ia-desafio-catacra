module Events
  # Cancels a published event (R11), synchronously and irreversibly.
  #
  # Under the event row lock (which re-reads the event) it checks that the event
  # is still published, saves status and cancelled_at in one write (default
  # validation context, so an event that already started can be cancelled) and
  # moves the tickets in the same transaction:
  #
  # 1. pending   -> cancelled
  # 2. confirmed -> refunded
  #
  # The order matters: GatewayResponseJob does not take the event lock, so a
  # pending ticket confirmed just before step 1 is still caught by step 2. A late
  # gateway answer only touches pending tickets, so it changes nothing afterwards.
  #
  # The event must be persisted: it is reloaded first, so unsaved changes on the
  # caller's copy are dropped.
  #
  # Returns a Result with success? and error, and writes nothing on failure:
  #
  # - :already_cancelled  the event is already cancelled (double click, stale tab)
  # - :not_cancellable    the event is a draft
  class Cancel
    Result = Data.define(:error) do
      def success?
        error.nil?
      end
    end

    def self.call(event)
      new(event).call
    end

    def initialize(event)
      @event = event
    end

    def call
      # Unsaved changes on the caller's copy (a failed update, for example) are
      # discarded: with_lock refuses a dirty record and they must never be saved.
      @event.reload.with_lock do
        next Result.new(error: :already_cancelled) if @event.cancelled?
        next Result.new(error: :not_cancellable) unless @event.published?

        @event.update!(status: "cancelled", cancelled_at: Time.current)
        reason = "event #{@event.public_id} cancelled"
        Ticket.transition_all!(@event.tickets, from: "pending", to: "cancelled", reason:)
        Ticket.transition_all!(@event.tickets, from: "confirmed", to: "refunded", reason:)
        Result.new(error: nil)
      end
    end
  end
end
