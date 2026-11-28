require "test_helper"

# R03 x R07 with real threads: purchases race against an edit that lowers the
# capacity. Both take the event row lock, so the outcome is always coherent:
# either the edit lands first (capacity 4, at most 4 seats sold) or it is
# rejected because more seats were already taken (capacity stays 10).
class Tickets::PurchaseCapacityConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  PURCHASES = 20
  CAPACITY = 10
  REDUCED = 4
  ROUNDS = 5
  TIMEOUT_SECONDS = 15

  setup do
    @event_ids = []
    @organizer = create_organizer
  end

  teardown do
    Ticket.where(event_id: @event_ids).delete_all
    Event.where(id: @event_ids).delete_all
    User.where(id: @organizer.id).delete_all
  end

  test "a capacity edit racing with purchases never leaves more occupied seats than capacity" do
    assert_operator ActiveRecord::Base.connection_pool.size, :>=, PURCHASES + 2

    outcomes = Array.new(ROUNDS) do |round|
      event = create_event(organizer: @organizer, capacity: CAPACITY, price_cents: 10_000)
      @event_ids << event.id

      purchases, (edit_accepted, edit_errors) = race(event)
      event.reload
      label = "round #{round + 1}"

      assert_equal PURCHASES, purchases.size, label
      assert_operator event.seats_occupied, :<=, event.capacity, label
      assert_equal event.seats_occupied, purchases.count(&:success?), label
      assert purchases.reject(&:success?).all? { |result| result.error == :sold_out }, label
      if edit_accepted
        assert_equal [ REDUCED, REDUCED ], [ event.capacity, event.seats_occupied ], label
      else
        assert_equal [ CAPACITY, CAPACITY ], [ event.capacity, event.seats_occupied ], label
        assert_includes edit_errors, "Lotação não pode ser menor que as vagas ocupadas", label
      end
      edit_accepted
    end
    puts "\n[capacity race] edit accepted in #{outcomes.count(true)} of #{ROUNDS} rounds" if ENV["VERBOSE"]
  end

  private
    def race(event)
      barrier = Concurrent::CyclicBarrier.new(PURCHASES + 1)
      threads = []
      form = { "name" => event.name, "starts_at" => event.starts_at.strftime("%Y-%m-%dT%H:%M"), "venue" => event.venue,
               "capacity" => REDUCED.to_s, "price" => "100,00" }

      Timeout.timeout(TIMEOUT_SECONDS) do
        threads = Array.new(PURCHASES) do |index|
          in_thread(barrier) do
            Tickets::Purchase.call(event_public_id: event.public_id, buyer_email: "c#{index}@example.com",
                                   card_number: "4000000000000001", channel: "partner")
          end
        end
        edit = in_thread(barrier) do
          record = Event.find(event.id)
          [ record.update_from_form(form), record.errors.full_messages ]
        end
        [ threads.map(&:value), edit.value ]
      end
    ensure
      threads.each { |thread| thread.kill if thread.alive? }
    end

    def in_thread(barrier)
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do |connection|
          connection.execute("SELECT 1")
          barrier.wait(TIMEOUT_SECONDS)
          yield
        end
      end
    end
end
