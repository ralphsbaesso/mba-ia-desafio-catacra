module PaymentGateway
  # Simulated payment gateway: the answer and its delay depend only on the last
  # four digits of the card. Delays sit in the lower half of the brief's ranges
  # (2-5 s and 30-40 s) to absorb the Solid Queue dispatch latency, and are
  # multiplied by GATEWAY_DELAY_SCALE (0 in the tests).
  class Simulated
    Response = Data.define(:approved, :delay)

    FAST = (2.0..3.5)
    SLOW = (30.0..36.0)
    OUTCOMES = {
      "0001" => [ true, FAST ],
      "0002" => [ false, FAST ],
      "0003" => [ true, SLOW ],
      "0004" => [ false, SLOW ]
    }.freeze
    DEFAULT_OUTCOME = [ false, FAST ].freeze

    def self.response_for(card_number)
      approved, range = OUTCOMES.fetch(card_number.to_s.last(4), DEFAULT_OUTCOME)
      Response.new(approved:, delay: Random.rand(range) * delay_scale)
    end

    MAX_DELAY_SCALE = 100.0

    # Only a finite value from 0 to MAX_DELAY_SCALE is accepted; anything else
    # (text, negative, Infinity, NaN, 1e999) falls back to 1.0, the evaluator's
    # default mode.
    def self.delay_scale
      scale = Float(ENV.fetch("GATEWAY_DELAY_SCALE", "1.0"), exception: false)
      scale&.finite? && scale.between?(0, MAX_DELAY_SCALE) ? scale : 1.0
    end
  end
end
