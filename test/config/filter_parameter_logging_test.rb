require "test_helper"

class FilterParameterLoggingTest < ActiveSupport::TestCase
  test "card numbers are filtered from logs" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

    filtered = filter.filter("card_number" => "4111111111110001", "cardNumber" => "4111111111110001", "name" => "Ana")

    assert_equal "[FILTERED]", filtered["card_number"]
    assert_equal "[FILTERED]", filtered["cardNumber"]
    assert_equal "Ana", filtered["name"]
  end
end
