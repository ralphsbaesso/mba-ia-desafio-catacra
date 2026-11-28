# Test helpers for the F08 event dashboard.
module PainelHelpers
  DASHBOARD_KEYS = %w[confirmed pending check_ins seats_available revenue refunded].freeze
  DASHBOARD_LABELS = [ "Confirmados", "Pendentes", "Check-ins", "Vagas disponíveis", "Receita", "Estornados" ].freeze

  # [confirmed, pending, check_ins, seats_available, revenue_cents, refunded]
  def dashboard_numbers(event)
    dashboard = Events::Dashboard.new(event)
    [ dashboard.confirmed, dashboard.pending, dashboard.check_ins, dashboard.seats_available,
      dashboard.revenue_cents, dashboard.refunded ]
  end
end

# Reads the dashboard rendered in the last response (integration tests).
module PainelPageHelpers
  # The six values keyed by their data-dashboard attribute.
  def dashboard_values
    PainelHelpers::DASHBOARD_KEYS.to_h do |key|
      elements = css_select("[data-dashboard='#{key}']")
      assert_equal 1, elements.size, "expected exactly one [data-dashboard=#{key}]"
      [ key, elements.first.text.strip ]
    end
  end

  def assert_dashboard(confirmed:, pending:, check_ins:, seats_available:, revenue:, refunded:)
    expected = { "confirmed" => confirmed, "pending" => pending, "check_ins" => check_ins,
                 "seats_available" => seats_available, "revenue" => revenue, "refunded" => refunded }
    assert_equal expected.transform_values(&:to_s), dashboard_values
  end

  def assert_no_dashboard
    assert_select "[data-dashboard]", count: 0
    PainelHelpers::DASHBOARD_LABELS.each { |label| assert_no_match label, response.body }
  end
end

ActiveSupport.on_load(:active_support_test_case) { include PainelHelpers }
ActiveSupport.on_load(:action_dispatch_integration_test) { include PainelPageHelpers }
