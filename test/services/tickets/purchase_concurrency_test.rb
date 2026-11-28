require "test_helper"

# R07 with real threads against PostgreSQL: outside the test transaction, each
# thread checks out its own connection before waiting at the barrier, so all 30
# purchases start together, each on its own connection.
class Tickets::PurchaseConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  THREADS = 30
  CAPACITY = 5
  ROUNDS = 3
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

  test "30 simultaneous purchases of an event with capacity 5: exactly 5 succeed and 25 are sold out" do
    pool = ActiveRecord::Base.connection_pool
    assert_operator pool.size, :>=, THREADS + 1, "the test needs DB_POOL >= #{THREADS + 1}"

    ROUNDS.times do |round|
      event = create_event(organizer: @organizer, capacity: CAPACITY)
      @event_ids << event.id

      results = burst(event)

      assert_equal THREADS, results.size, "round #{round + 1}"
      assert_equal CAPACITY, results.count(&:success?), "round #{round + 1}: #{results.map(&:error).tally}"
      assert_equal THREADS - CAPACITY, results.count { |result| result.error == :sold_out }, "round #{round + 1}"
      assert_equal CAPACITY, event.reload.seats_occupied, "round #{round + 1}"
      assert_equal 0, event.seats_available
      assert_equal CAPACITY, Ticket.where(event_id: event.id).count
    end
  end

  private
    def burst(event)
      barrier = Concurrent::CyclicBarrier.new(THREADS)
      threads = []

      Timeout.timeout(TIMEOUT_SECONDS) do
        threads = Array.new(THREADS) do |index|
          Thread.new do
            ActiveRecord::Base.connection_pool.with_connection do |connection|
              connection.execute("SELECT 1") # really connected before the start line
              barrier.wait(TIMEOUT_SECONDS)
              Tickets::Purchase.call(event_public_id: event.public_id, buyer_email: "comprador#{index}@example.com",
                                     card_number: "4000000000000001", channel: "partner")
            end
          end
        end
        threads.map(&:value)
      end
    ensure
      threads.each { |thread| thread.kill if thread.alive? }
    end
end
