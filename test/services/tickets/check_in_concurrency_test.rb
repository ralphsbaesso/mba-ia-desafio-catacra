require "test_helper"

# R10 atomicity with real threads against PostgreSQL: outside the test
# transaction, 10 threads check in the same code at once; the conditional
# UPDATE lets exactly one of them through.
class Tickets::CheckInConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  THREADS = 10
  ROUNDS = 3
  TIMEOUT_SECONDS = 15

  setup do
    @organizer = create_organizer
    @event = create_event(organizer: @organizer)
  end

  teardown do
    Ticket.where(event_id: @event.id).delete_all
    Event.where(id: @event.id).delete_all
    User.where(id: @organizer.id).delete_all
  end

  test "10 simultaneous check-ins of the same code: exactly 1 granted and 9 already used" do
    assert_operator ActiveRecord::Base.connection_pool.size, :>=, THREADS + 1, "the test needs DB_POOL >= #{THREADS + 1}"

    ROUNDS.times do |round|
      ticket = create_ticket(event: @event)

      results = burst(ticket.code)

      assert_equal({ granted: 1, already_used: THREADS - 1 }, results.tally, "round #{round + 1}")
      ticket.reload
      assert_equal "confirmed", ticket.status
      assert_not_nil ticket.checked_in_at
    end
  end

  private
    def burst(code)
      barrier = Concurrent::CyclicBarrier.new(THREADS)
      threads = []

      Timeout.timeout(TIMEOUT_SECONDS) do
        threads = Array.new(THREADS) do |index|
          Thread.new do
            ActiveRecord::Base.connection_pool.with_connection do |connection|
              connection.execute("SELECT 1") # really connected before the start line
              event = Event.find(@event.id)
              barrier.wait(TIMEOUT_SECONDS)
              Tickets::CheckIn.call(event:, code: index.even? ? code : " #{code.downcase} ")
            end
          end
        end
        threads.map(&:value)
      end
    ensure
      threads.each { |thread| thread.kill if thread.alive? }
    end
end
