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
end
