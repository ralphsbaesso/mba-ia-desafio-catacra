require "test_helper"

class HomeTest < ActionDispatch::IntegrationTest
  test "home page renders the empty storefront" do
    get root_path

    assert_response :success
    assert_select "h1", "Catraca"
    assert_select "nav a[href=?]", root_path
  end

  test "health check responds 200" do
    get rails_health_check_path

    assert_response :success
  end
end
