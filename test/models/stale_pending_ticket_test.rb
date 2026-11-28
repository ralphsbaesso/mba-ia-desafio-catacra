require "test_helper"

class StalePendingTicketTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @event = create_event(capacity: 2)
  end

  test "grace period is above the slowest gateway delay and scales with GATEWAY_DELAY_SCALE" do
    with_scale("1.0") { assert_equal 180.seconds, Ticket.stale_pending_after }
    with_scale("2") { assert_equal 360.seconds, Ticket.stale_pending_after }
    with_scale("0") { assert_equal 60.seconds, Ticket.stale_pending_after }
    with_scale("1.0") { assert_operator Ticket.stale_pending_after, :>, PaymentGateway::Simulated::SLOW.max.seconds + 60 }
  end

  test "an old pending ticket is declined and frees its seat" do
    old = create_ticket(event: @event, status: "pending", created_at: 10.minutes.ago)
    create_ticket(event: @event, status: "confirmed")
    assert_equal 0, @event.seats_available

    assert_equal 1, Ticket.decline_stale_pending!

    assert old.reload.declined?
    assert_equal 1, @event.seats_available
  end

  test "a recent pending ticket is not touched" do
    recent = create_ticket(event: @event, status: "pending", created_at: 30.seconds.ago)

    assert_equal 0, Ticket.decline_stale_pending!
    assert recent.reload.pending?
  end

  test "tickets that left pending are never touched" do
    tickets = %w[confirmed declined cancelled refunded].map { |status| create_ticket(event: @event, status:, created_at: 1.day.ago) }

    assert_equal 0, Ticket.decline_stale_pending!
    assert_equal %w[confirmed declined cancelled refunded], tickets.map { |ticket| ticket.reload.status }
  end

  test "the recurring job declines stale tickets and is scheduled every minute in production" do
    old = create_ticket(event: @event, status: "pending", created_at: 1.hour.ago)

    Tickets::DeclineStalePendingJob.perform_now

    assert old.reload.declined?
    task = YAML.load_file(Rails.root.join("config/recurring.yml")).dig("production", "decline_stale_pending_tickets")
    assert_equal({ "class" => "Tickets::DeclineStalePendingJob", "schedule" => "every minute" }, task)
  end

  private
    def with_scale(value)
      previous = ENV["GATEWAY_DELAY_SCALE"]
      ENV["GATEWAY_DELAY_SCALE"] = value
      yield
    ensure
      ENV["GATEWAY_DELAY_SCALE"] = previous
    end
end
