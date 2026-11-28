module Events
  # The six numbers of the event dashboard (R12), read-only and computed at read
  # time from the tickets of every channel (no stored counters).
  #
  # Everything comes from a single SELECT: the event row is reloaded through
  # Event.with_seat_counts (the one definition of R05) with the ticket counts and
  # the revenue joined in the same statement, so the numbers come from one
  # database snapshot and never contradict each other. The reloaded row also
  # carries the saved capacity and status, so a page re-rendered after an invalid
  # edit shows the stored values, never what was typed.
  class Dashboard
    STATS = {
      confirmed: "COUNT(*) FILTER (WHERE tickets.status = 'confirmed')",
      pending: "COUNT(*) FILTER (WHERE tickets.status = 'pending')",
      check_ins: "COUNT(*) FILTER (WHERE tickets.status = 'confirmed' AND tickets.checked_in_at IS NOT NULL)",
      revenue_cents: "COALESCE(SUM(tickets.price_cents) FILTER (WHERE tickets.status = 'confirmed'), 0)",
      refunded: "COUNT(*) FILTER (WHERE tickets.status = 'refunded')"
    }.freeze

    STATS_JOIN = <<~SQL.squish.freeze
      CROSS JOIN LATERAL (
        SELECT #{STATS.map { |name, sql| "#{sql} AS dashboard_#{name}" }.join(", ")}
        FROM tickets WHERE tickets.event_id = events.id
      ) AS dashboard_stats
    SQL

    attr_reader :event, :confirmed, :pending, :check_ins, :seats_available, :revenue_cents, :refunded

    def initialize(event)
      @event = event
      snapshot = Event.with_seat_counts.joins(STATS_JOIN).select("dashboard_stats.*").find(event.id)
      STATS.each_key { |name| instance_variable_set(:"@#{name}", snapshot[:"dashboard_#{name}"].to_i) }
      @seats_available = snapshot.seats_available
    end
  end
end
