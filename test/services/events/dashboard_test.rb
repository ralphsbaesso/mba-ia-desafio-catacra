require "test_helper"

class Events::DashboardTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @event = create_event(capacity: 10, price_cents: 10_000)
  end

  test "counts every ticket status with the definitions of R12" do
    create_ticket(event: @event, status: "confirmed", price_cents: 10_000)
    create_ticket(event: @event, status: "confirmed", price_cents: 15_000, checked_in_at: Time.current)
    create_ticket(event: @event, status: "confirmed", price_cents: 12_500, channel: "partner")
    create_ticket(event: @event, status: "pending", price_cents: 20_000)
    create_ticket(event: @event, status: "declined", price_cents: 30_000)
    create_ticket(event: @event, status: "cancelled", price_cents: 40_000)
    create_ticket(event: @event, status: "refunded", price_cents: 50_000)
    create_ticket(event: @event, status: "refunded", price_cents: 50_000, checked_in_at: Time.current)

    # confirmed 3 (one checked in), pending 1, seats 10 - 4, revenue of the confirmed only, refunded 2
    assert_equal [ 3, 1, 1, 6, 37_500, 2 ], dashboard_numbers(@event)
  end

  test "event without tickets shows zeros and the whole capacity" do
    assert_equal [ 0, 0, 0, 10, 0, 0 ], dashboard_numbers(@event)
  end

  test "draft event shows the whole capacity" do
    draft = create_event(status: "draft", capacity: 7)

    assert_equal [ 0, 0, 0, 7, 0, 0 ], dashboard_numbers(draft)
  end

  test "cancelled event has no seats available even with free capacity" do
    event = create_event(capacity: 10)
    create_ticket(event:, status: "refunded")
    create_ticket(event:, status: "cancelled")
    event.update_columns(status: "cancelled", cancelled_at: Time.current)

    assert_equal [ 0, 0, 0, 0, 0, 1 ], dashboard_numbers(event)
  end

  test "a refunded ticket that was checked in is not a check-in" do
    create_ticket(event: @event, status: "refunded", checked_in_at: Time.current)

    assert_equal [ 0, 0, 0, 10, 0, 1 ], dashboard_numbers(@event)
  end

  test "tickets of other events never count" do
    other = create_event(organizer: @event.organizer)
    create_ticket(event: other, status: "confirmed", checked_in_at: Time.current)
    create_ticket(event: other, status: "pending")
    create_ticket(event: other, status: "refunded")
    create_ticket(event: @event, status: "confirmed")

    assert_equal [ 1, 0, 0, 9, 10_000, 0 ], dashboard_numbers(@event)
  end

  test "all numbers come from a single query and reading them runs none" do
    create_ticket(event: @event, status: "confirmed")
    create_ticket(event: @event, status: "pending")
    event = Event.find(@event.id)

    dashboard = nil
    queries = sql_statements { dashboard = Events::Dashboard.new(event) }
    assert_equal 1, queries.size, queries.join("\n")
    assert_equal 1, queries.first.scan(/FROM "?tickets"?/i).size, "one aggregate over tickets"

    numbers = nil
    reads = sql_statements { numbers = read_numbers(dashboard) }
    assert_empty reads
    assert_equal [ 1, 1, 0, 8, 10_000, 0 ], numbers
  end

  test "unsaved event gives zeros and its typed capacity without querying" do
    event = @event.organizer.events.new(capacity: 4, price_cents: 10_000)

    numbers = nil
    queries = sql_statements { numbers = dashboard_numbers(event) }
    assert_empty queries
    assert_equal [ 0, 0, 0, 4, 0, 0 ], numbers
  end

  test "seats available come from the same aggregate (Event#seats_occupied reads it)" do
    create_ticket(event: @event, status: "confirmed")
    create_ticket(event: @event, status: "pending")
    create_ticket(event: @event, status: "declined")

    snapshot = Events::Dashboard.relation.find(@event.id)
    assert_equal 2, snapshot[:seats_occupied_count]
    assert_equal 8, snapshot.seats_available
  end

  test "uses the saved capacity, not a value typed in an invalid edit" do
    create_ticket(event: @event, status: "pending")
    @event.capacity = 2

    assert_equal 9, Events::Dashboard.new(@event).seats_available
  end

  test "revenue adds the price in force at each real purchase (R03)" do
    buy = ->(card) { Tickets::Purchase.call(event_public_id: @event.public_id, buyer_email: "f08@example.com", card_number: card, channel: "storefront") }

    perform_enqueued_jobs do
      buy.call("4000000000000001")
      @event.update!(price_cents: 15_000)
      buy.call("4000000000000001")
      buy.call("4000000000000002")
    end
    buy.call("4000000000000003")

    assert_equal %w[confirmed:10000 confirmed:15000 declined:15000 pending:15000],
                 @event.tickets.order(:id).map { |ticket| "#{ticket.status}:#{ticket.price_cents}" }
    assert_equal [ 2, 1, 0, 7, 25_000, 0 ], dashboard_numbers(@event.reload)

    perform_enqueued_jobs
    assert_equal [ 3, 0, 0, 7, 40_000, 0 ], dashboard_numbers(@event.reload)
  end

  private
    def sql_statements(&block)
      statements = []
      callback = ->(event) { statements << event.payload[:sql] unless event.payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record", &block)
      statements
    end

    def read_numbers(dashboard)
      [ dashboard.confirmed, dashboard.pending, dashboard.check_ins, dashboard.seats_available,
        dashboard.revenue_cents, dashboard.refunded ]
    end
end
