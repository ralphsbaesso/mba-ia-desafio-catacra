require "test_helper"

class Api::Partner::BoundaryTest < ActionDispatch::IntegrationTest
  test "an exception on a web route keeps the regular HTML error page" do
    with_all_exceptions_shown do
      with_stubbed(Event, :on_sale, -> { raise "boom" }) { get root_path }
    end

    assert_response :internal_server_error
    assert_equal "text/html", response.media_type
    assert_equal File.read(Rails.public_path.join("500.html")), response.body
  end

  test "the same exception under /api/partner answers 500 internal_error in JSON" do
    with_all_exceptions_shown do
      with_stubbed(Event, :on_sale, -> { raise "boom" }) { partner_get "/api/partner/events" }
    end

    assert_api_error :internal_server_error, "internal_error"
  end

  test "paths with repeated slashes are still the API: 401 in JSON without key" do
    [ "http://www.example.com//api/partner/events", "/api//partner/events", "/api/partner//events",
      "/api/partner/tickets//tkt_abcdefghij" ].each do |path|
      get path

      assert_api_error :unauthorized, "unauthorized"
    end
  end

  test "method override does not apply to the API: POST with _method=DELETE without key is 401" do
    post "/api/partner/events/evt_x/purchases", params: "_method=DELETE",
                                                headers: { "Content-Type" => "application/x-www-form-urlencoded" }
    assert_api_error :unauthorized, "unauthorized"

    post "/api/partner/events/evt_x/purchases", headers: { "X-HTTP-Method-Override" => "DELETE" }
    assert_api_error :unauthorized, "unauthorized"
  end

  private
    # Production error handling: every exception rendered by ShowExceptions
    # with the public error pages (tests default to :rescuable only).
    def with_all_exceptions_shown(&block)
      env_config = Rails.application.env_config
      previous = env_config["action_dispatch.show_exceptions"]
      env_config["action_dispatch.show_exceptions"] = :all
      with_production_error_pages(&block)
    ensure
      env_config["action_dispatch.show_exceptions"] = previous
    end
end
