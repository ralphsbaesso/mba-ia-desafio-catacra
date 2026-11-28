require "test_helper"

# R11 against R07 with real threads on PostgreSQL (outside the test transaction):
# the cancellation and the purchases share the event row lock.
class Events::CancelConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  PURCHASES = 20
  ROUNDS = 3

  setup do
    @organizer = create_organizer
    @event_ids = []
  end

  teardown do
    Ticket.where(event_id: @event_ids).delete_all
    Event.where(id: @event_ids).delete_all
    User.where(id: @organizer.id).delete_all
  end

  test "cancellation racing purchases leaves no pending or confirmed ticket and accepts no later purchase" do
    assert_operator ActiveRecord::Base.connection_pool.size, :>=, PURCHASES + 2

    ROUNDS.times do |round|
      event = create_event(organizer: @organizer, capacity: 100)
      @event_ids << event.id
      create_ticket(event:, status: "confirmed")
      create_ticket(event:, status: "pending")

      results = run_simultaneously(PURCHASES + 1) do |index|
        if index == PURCHASES / 2
          Events::Cancel.call(Event.find(event.id))
          [ :cancel, Event.find(event.id).cancelled_at ]
        else
          [ :purchase, Tickets::Purchase.call(event_public_id: event.public_id, buyer_email: "c#{index}@example.com",
                                              card_number: "4000000000000001", channel: "partner") ]
        end
      end

      cancelled_at = results.find { |kind, _| kind == :cancel }.last
      purchases = results.select { |kind, _| kind == :purchase }.map(&:last)
      assert event.reload.cancelled?, "round #{round + 1}"
      assert_equal 0, event.tickets.where(status: %w[pending confirmed]).count, "round #{round + 1}"
      assert purchases.all? { |result| result.success? || result.error == :event_not_available },
             "round #{round + 1}: #{purchases.map(&:error).tally}"
      accepted = purchases.select(&:success?).map(&:ticket)
      assert accepted.all? { |ticket| ticket.created_at <= cancelled_at }, "round #{round + 1}: purchase accepted after cancelling"
      assert_equal accepted.size + 2, event.tickets.count, "round #{round + 1}"
      assert_equal 0, event.seats_available
    end
  end

  test "two simultaneous cancellations: one succeeds, the other is not cancellable" do
    event = create_event(organizer: @organizer)
    @event_ids << event.id
    ticket = create_ticket(event:, status: "confirmed")

    results = run_simultaneously(2) { Events::Cancel.call(Event.find(event.id)) }

    assert_equal [ nil, :not_cancellable ], results.map(&:error).sort_by(&:to_s)
    assert event.reload.cancelled?
    assert ticket.reload.refunded?
  end
end
