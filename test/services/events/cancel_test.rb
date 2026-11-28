require "test_helper"

class Events::CancelTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @event = create_event(capacity: 5)
  end

  test "a published event becomes cancelled with cancelled_at" do
    freeze_time do
      result = Events::Cancel.call(@event)

      assert result.success?
      assert_nil result.error
      @event.reload
      assert @event.cancelled?
      assert_equal Time.current, @event.cancelled_at
    end
  end

  test "pending tickets are cancelled, confirmed refunded and declined left alone" do
    tickets = create_tickets_in_every_status(@event)
    checked_in = create_ticket(event: @event, status: "confirmed", checked_in_at: 1.hour.ago)
    other_event_ticket = create_ticket(event: create_event, status: "confirmed")

    Events::Cancel.call(@event)

    assert_equal %w[cancelled refunded declined], tickets.values.map { |ticket| ticket.reload.status }
    assert checked_in.reload.refunded?
    assert checked_in.checked_in?, "checked_in_at is preserved"
    assert other_event_ticket.reload.confirmed?
  end

  test "unsaved changes on the given copy are discarded, never saved" do
    @event.name = "Nome não salvo"

    assert Events::Cancel.call(@event).success?
    assert_equal "Evento Teste", @event.reload.name
    assert @event.cancelled?
  end

  test "an event without tickets is cancelled" do
    assert Events::Cancel.call(@event).success?
    assert @event.reload.cancelled?
  end

  test "available seats drop to zero" do
    create_ticket(event: @event, status: "confirmed")
    assert_equal 4, @event.seats_available

    Events::Cancel.call(@event)

    assert_equal 0, @event.reload.seats_available
    assert_equal 0, Event.with_seat_counts.find(@event.id).seats_available
  end

  test "an event that already started can still be cancelled" do
    @event.update_columns(starts_at: 1.hour.ago)

    assert Events::Cancel.call(@event).success?
    assert @event.reload.cancelled?
  end

  test "a draft is not cancellable and nothing changes" do
    draft = create_event(status: "draft")

    result = Events::Cancel.call(draft)

    assert_not result.success?
    assert_equal :not_cancellable, result.error
    assert draft.reload.draft?
    assert_nil draft.cancelled_at
  end

  test "a cancelled event is not cancellable again and its tickets do not move" do
    Events::Cancel.call(@event)
    cancelled_at = @event.reload.cancelled_at
    late = create_ticket(event: @event, status: "confirmed")

    result = Events::Cancel.call(@event)

    assert_not result.success?
    assert_equal :already_cancelled, result.error
    assert_equal cancelled_at, @event.reload.cancelled_at
    assert late.reload.confirmed?
  end

  test "a stale in-memory copy re-reads the event under the lock" do
    stale = Event.find(@event.id)
    Events::Cancel.call(@event)

    assert_equal :already_cancelled, Events::Cancel.call(stale).error
  end

  test "a cancelled event cannot be edited, published or reverted" do
    Events::Cancel.call(@event)
    @event.reload

    assert_not @event.update(name: "Outro")
    assert_not Events::Cancel.call(@event).success?
    assert_not @event.reload.update_from_form("name" => "Outro", "starts_at" => 40.days.from_now.strftime("%Y-%m-%dT%H:%M"),
                                       "venue" => "Outro", "capacity" => "10", "price" => "10")
    assert_not @event.reload.publish!
    assert_not Event.find(@event.id).update(status: "published")
    assert @event.reload.cancelled?
    assert_equal "Evento Teste", @event.name
  end

  test "a cancelled event leaves the storefront and refuses purchases" do
    Events::Cancel.call(@event)

    assert_not_includes Event.on_sale, @event
    result = Tickets::Purchase.call(event_public_id: @event.public_id, buyer_email: "ana@example.com",
                                    card_number: "4000000000000001", channel: "storefront")
    assert_equal :event_not_available, result.error
    assert_equal 0, @event.tickets.count
  end

  test "a late gateway answer leaves a cancelled ticket cancelled" do
    slow = Tickets::Purchase.call(event_public_id: @event.public_id, buyer_email: "ana@example.com",
                                  card_number: "4000000000000003", channel: "storefront").ticket
    assert slow.pending?
    assert_enqueued_jobs 1, only: GatewayResponseJob

    Events::Cancel.call(@event)
    assert slow.reload.cancelled?

    perform_enqueued_jobs(only: GatewayResponseJob)
    assert slow.reload.cancelled?, "the scheduled (approving) gateway job ran after the cancellation"

    [ true, false ].each { |approved| GatewayResponseJob.perform_now(slow.id, approved) }
    assert slow.reload.cancelled?
  end

  test "pending tickets are cancelled before confirmed ones are refunded" do
    calls = []
    original = Ticket.method(:transition_all!)
    with_stubbed(Ticket, :transition_all!, ->(scope, **args) { calls << args.values_at(:from, :to); original.call(scope, **args) }) do
      Events::Cancel.call(@event)
    end

    assert_equal [ %w[pending cancelled], %w[confirmed refunded] ], calls
  end
end
