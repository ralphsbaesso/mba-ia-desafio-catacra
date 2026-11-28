require "test_helper"

class MoneyHelperTest < ActionView::TestCase
  test "format_brl formats cents as reais" do
    assert_equal "R$ 100,00", format_brl(10_000)
    assert_equal "R$ 1.234,56", format_brl(123_456)
    assert_equal "R$ 0,05", format_brl(5)
    assert_equal "R$ 1.000.000,00", format_brl(100_000_000)
    assert_equal "R$ 0,00", format_brl(nil)
  end
end
