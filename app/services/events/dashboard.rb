module Events
  # The six numbers of the event dashboard (R12), read-only and computed at read
  # time from the tickets of every channel (no stored counters).
  #
  # Everything comes from a single SELECT with a single aggregate over the
  # event's tickets: the event row is reloaded with the ticket counts, the
  # revenue and the occupied seats (Ticket::OCCUPYING_STATUSES) joined in the
  # same statement, so the numbers come from one database snapshot and never
  # contradict each other. The occupied count is exposed as seats_occupied_count,
  # the attribute Event#seats_occupied reads, so seats available still come from
  # Event#seats_available (the one definition of R05). The reloaded row carries
  # the saved capacity and status, so a page re-rendered after an invalid edit
  # shows the stored values, never what was typed.
  #
  # An unsaved event has no tickets: zeros, and Event#seats_available of the
  # record itself.
  class Dashboard
    STATS = {
      confirmed: "COUNT(*) FILTER (WHERE tickets.status = 'confirmed')",
      pending: "COUNT(*) FILTER (WHERE tickets.status = 'pending')",
      check_ins: "COUNT(*) FILTER (WHERE tickets.status = 'confirmed' AND tickets.checked_in_at IS NOT NULL)",
      revenue_cents: "COALESCE(SUM(tickets.price_cents) FILTER (WHERE tickets.status = 'confirmed'), 0)",
      refunded: "COUNT(*) FILTER (WHERE tickets.status = 'refunded')"
    }.freeze

    OCCUPIED = "COUNT(*) FILTER (WHERE tickets.status IN (#{Ticket::OCCUPYING_STATUSES.map { |status| "'#{status}'" }.join(", ")}))".freeze

    STATS_JOIN = <<~SQL.squish.freeze
      CROSS JOIN LATERAL (
        SELECT #{STATS.map { |name, sql| "#{sql} AS dashboard_#{name}" }.join(", ")},
               #{OCCUPIED} AS seats_occupied_count
        FROM tickets WHERE tickets.event_id = events.id
      ) AS dashboard_stats
    SQL

    attr_reader :event, :confirmed, :pending, :check_ins, :seats_available, :revenue_cents, :refunded

    def self.relation
      Event.joins(STATS_JOIN).select(Event.arel_table[Arel.star], "dashboard_stats.*")
    end

    def initialize(event)
      @event = event
      snapshot = self.class.relation.find(event.id) unless event.new_record?
      STATS.each_key { |name| instance_variable_set(:"@#{name}", snapshot ? snapshot[:"dashboard_#{name}"].to_i : 0) }
      @seats_available = (snapshot || event).seats_available
    end
  end
end
