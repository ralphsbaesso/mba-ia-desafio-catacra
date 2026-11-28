# Test helpers for F07 (event cancellation).
module CancelamentoHelpers
  # One ticket in each status of interest, keyed by status.
  def create_tickets_in_every_status(event)
    %w[pending confirmed declined].index_with { |status| create_ticket(event:, status:) }
  end

  # Runs +count+ blocks at the same time, each on its own database connection
  # (outside the test transaction), and returns their values in order.
  def run_simultaneously(count, timeout: 15)
    barrier = Concurrent::CyclicBarrier.new(count)
    threads = []
    Timeout.timeout(timeout) do
      threads = Array.new(count) do |index|
        Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do |connection|
            connection.execute("SELECT 1")
            barrier.wait(timeout)
            yield index
          end
        end
      end
      threads.map(&:value)
    end
  ensure
    threads.each { |thread| thread.kill if thread.alive? }
  end
end

ActiveSupport.on_load(:active_support_test_case) { include CancelamentoHelpers }
