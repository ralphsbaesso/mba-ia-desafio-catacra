require "test_helper"

class PaymentGateway::SimulatedTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  EXPECTED = {
    "0001" => [ true, 2.0..3.5 ], "0002" => [ false, 2.0..3.5 ], "0003" => [ true, 30.0..36.0 ],
    "0004" => [ false, 30.0..36.0 ], "0009" => [ false, 2.0..3.5 ], "1234" => [ false, 2.0..3.5 ]
  }.freeze

  def with_scale(value)
    previous = ENV["GATEWAY_DELAY_SCALE"]
    ENV["GATEWAY_DELAY_SCALE"] = value
    yield
  ensure
    ENV["GATEWAY_DELAY_SCALE"] = previous
  end

  test "answer and delay range by card ending with scale 1" do
    with_scale("1.0") do
      EXPECTED.each do |ending, (approved, range)|
        20.times do
          response = PaymentGateway::Simulated.response_for("400000000000#{ending}")
          assert_equal approved, response.approved, ending
          assert_includes range, response.delay, ending
        end
      end
    end
  end

  test "scale 0 removes the delay without changing the answer" do
    with_scale("0") do
      EXPECTED.each do |ending, (approved, _range)|
        response = PaymentGateway::Simulated.response_for("400000000000#{ending}")
        assert_equal [ approved, 0.0 ], [ response.approved, response.delay ]
      end
    end
  end

  test "invalid scale falls back to 1" do
    [ "abc", "", "-1", "1e999", "Infinity", "-Infinity", "NaN", "100.5" ].each do |value|
      with_scale(value) do
        assert_equal 1.0, PaymentGateway::Simulated.delay_scale, value
        assert_includes 2.0..3.5, PaymentGateway::Simulated.response_for("4000000000000001").delay, value
      end
    end
  end

  test "a purchase with an absurd scale still answers and enqueues the job with the default delay" do
    event = create_event(capacity: 1)

    with_scale("1e999") do
      result = Tickets::Purchase.call(event_public_id: event.public_id, buyer_email: "ana@example.com",
                                      card_number: "4000000000000001", channel: "partner")

      assert result.success?
      job = enqueued_jobs.find { |payload| payload[:job] == GatewayResponseJob }
      assert_in_delta Time.current.to_f + 2.75, job[:at], 1.0
      assert_equal 180.seconds, Ticket.stale_pending_after
    end
  end

  test "finite scales from 0 to 100 are kept" do
    { "0" => 0.0, "0.5" => 0.5, "2" => 2.0, "100" => 100.0 }.each do |value, expected|
      with_scale(value) { assert_equal expected, PaymentGateway::Simulated.delay_scale, value }
    end
  end
end
