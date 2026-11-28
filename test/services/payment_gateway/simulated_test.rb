require "test_helper"

class PaymentGateway::SimulatedTest < ActiveSupport::TestCase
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
    with_scale("abc") do
      assert_includes 2.0..3.5, PaymentGateway::Simulated.response_for("4000000000000001").delay
    end
  end
end
