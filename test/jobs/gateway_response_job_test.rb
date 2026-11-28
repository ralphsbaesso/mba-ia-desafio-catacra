require "test_helper"

class GatewayResponseJobTest < ActiveJob::TestCase
  setup do
    @event = create_event(capacity: 5)
  end

  test "approval confirms a pending ticket" do
    ticket = create_ticket(event: @event, status: "pending")

    GatewayResponseJob.perform_now(ticket.id, true)

    assert ticket.reload.confirmed?
  end

  test "refusal declines a pending ticket and frees the seat" do
    ticket = create_ticket(event: @event, status: "pending")
    assert_equal 1, @event.seats_occupied

    GatewayResponseJob.perform_now(ticket.id, false)

    assert ticket.reload.declined?
    assert_equal 0, @event.seats_occupied
  end

  test "a ticket that already left pending is not changed" do
    %w[confirmed declined cancelled refunded].each do |status|
      ticket = create_ticket(event: @event, status:)
      [ true, false ].each { |approved| GatewayResponseJob.perform_now(ticket.id, approved) }

      assert_equal status, ticket.reload.status
    end
  end

  test "running twice changes nothing the second time" do
    ticket = create_ticket(event: @event, status: "pending")

    assert ticket.apply_gateway_response!(true)
    assert_not ticket.apply_gateway_response!(false)
    assert ticket.reload.confirmed?
  end

  test "missing ticket is ignored" do
    assert_nothing_raised { GatewayResponseJob.perform_now(-1, true) }
  end

  test "logs the transition without card data" do
    ticket = create_ticket(event: @event, status: "pending")
    output = StringIO.new
    previous = Rails.logger
    begin
      Rails.logger = ActiveSupport::Logger.new(output)
      GatewayResponseJob.perform_now(ticket.id, true)
    ensure
      Rails.logger = previous
    end

    assert_match "[ticket] #{ticket.public_id} pending -> confirmed", output.string
  end

  test "retries on errors" do
    assert_includes GatewayResponseJob.rescue_handlers.map(&:first), "StandardError"
    assert_not GatewayResponseJob.enqueue_after_transaction_commit
  end

  test "every retry ends well before the stale-pending sweep window (default scale)" do
    previous = ENV["GATEWAY_DELAY_SCALE"]
    ENV["GATEWAY_DELAY_SCALE"] = "1.0"
    worst_case = PaymentGateway::Simulated::SLOW.max.seconds + GatewayResponseJob.max_retry_span

    assert_equal 23.seconds, GatewayResponseJob.max_retry_span
    assert_operator worst_case + 60.seconds, :<, Ticket.stale_pending_after
  ensure
    ENV["GATEWAY_DELAY_SCALE"] = previous
  end

  test "a failing attempt is retried after the fixed short wait" do
    ticket = create_ticket(event: @event, status: "pending")
    failing = ->(_approved) { raise ActiveRecord::ConnectionNotEstablished, "db down" }

    freeze_time do
      with_stubbed(Ticket, :find_by, ->(**) { ticket.tap { |t| t.define_singleton_method(:apply_gateway_response!, &failing) } }) do
        GatewayResponseJob.perform_now(ticket.id, true)
      end
      job = enqueued_jobs.last
      assert_equal "GatewayResponseJob", job[:job].name
      assert_in_delta 5.seconds.from_now.to_f, job[:at], 5 * 0.15 + 0.01
    end
  end

  test "a late approval for a ticket that left pending is logged as a warning, without card data" do
    ticket = create_ticket(event: @event, status: "cancelled")
    output = StringIO.new
    previous = Rails.logger
    begin
      Rails.logger = ActiveSupport::Logger.new(output).tap { |logger| logger.formatter = ->(severity, _, _, message) { "#{severity} #{message}\n" } }
      GatewayResponseJob.perform_now(ticket.id, true)
      GatewayResponseJob.perform_now(ticket.id, false)
    ensure
      Rails.logger = previous
    end

    lines = output.string.lines.grep(/ignored/)
    assert_equal [ "WARN [ticket] #{ticket.public_id} gateway approved ignored: no longer pending",
                   "INFO [ticket] #{ticket.public_id} gateway declined ignored: no longer pending" ], lines.map(&:strip)
    assert ticket.reload.cancelled?
    assert_no_match(/\d{16}/, output.string)
  end
end
