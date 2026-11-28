require "test_helper"

class EventSeatsTest < ActiveSupport::TestCase
  setup do
    @event = create_event(capacity: 10)
    %w[pending pending confirmed declined cancelled refunded].each { |status| create_ticket(event: @event, status:) }
  end

  test "pending and confirmed tickets take a seat; declined, cancelled and refunded do not" do
    assert_equal 3, @event.seats_occupied
    assert_equal 7, @event.seats_available
  end

  test "a new event has every seat available" do
    assert_equal 0, create_event(capacity: 4).seats_occupied
    assert_equal 4, Event.new(capacity: 4).seats_available
  end

  test "a cancelled event has no seat available" do
    event = create_event(status: "cancelled", capacity: 10)
    create_ticket(event:, status: "refunded")

    assert_equal 0, event.seats_available
  end

  test "seats available never goes below zero" do
    @event.update_columns(capacity: 1)

    assert_equal 0, @event.reload.seats_available
  end

  test "with_seat_counts loads the same numbers in a single query" do
    other = create_event(capacity: 2)
    create_ticket(event: other, status: "confirmed")
    empty = create_event(capacity: 3)

    queries = []
    callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" }
    events = ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      Event.where(id: [ @event, other, empty ]).with_seat_counts.order(:id).map { |event| [ event.seats_occupied, event.seats_available ] }
    end

    assert_equal [ [ 3, 7 ], [ 1, 1 ], [ 0, 3 ] ], events
    assert_equal 1, queries.size
  end

  test "capacity cannot drop below the occupied seats" do
    @event.capacity = 2
    assert_not @event.save
    assert_includes @event.errors.full_messages, "Lotação não pode ser menor que as vagas ocupadas"

    @event.capacity = 3
    assert @event.save
  end

  test "seats available use the saved capacity, not a typed one" do
    @event.capacity = 1
    assert_equal 7, @event.seats_available
    assert_not @event.save
    assert_equal 7, @event.seats_available

    assert_equal 2, Event.new(capacity: 2).seats_available
  end
end
