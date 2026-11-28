require "test_helper"

# Unit tests of the PartnerApiBoundary safety net, with stub Rack apps behind it.
class Api::Partner::BoundaryMiddlewareTest < ActiveSupport::TestCase
  SECRET = "card 4000000000000001 of ana@example.com".freeze

  test "an app that raises under /api/partner answers 500 internal_error in JSON" do
    status, headers, body = call_boundary("/api/partner/events") { raise ArgumentError, SECRET }

    assert_equal 500, status
    assert_match %r{\Aapplication/json}, headers["content-type"]
    assert_equal({ "error" => "internal_error" }, JSON.parse(body.join))
  end

  test "an app that answers 502 in HTML under /api/partner becomes internal_error in JSON" do
    status, _headers, body = call_boundary("/api/partner/tickets/tkt_abcdefghij") do
      [ 502, { "content-type" => "text/html" }, [ "<h1>Bad Gateway</h1>" ] ]
    end

    assert_equal [ 502, { "error" => "internal_error" } ], [ status, JSON.parse(body.join) ]
  end

  test "HTML 404 and other 4xx under /api/partner become not_found and invalid_request" do
    status, _headers, body = call_boundary("/api/partner/nope") { [ 404, { "content-type" => "text/html" }, [ "x" ] ] }
    assert_equal [ 404, { "error" => "not_found" } ], [ status, JSON.parse(body.join) ]

    status, _headers, body = call_boundary("/api/partner/events") { [ 400, { "content-type" => "text/html" }, [ "x" ] ] }
    assert_equal [ 400, { "error" => "invalid_request" } ], [ status, JSON.parse(body.join) ]
  end

  test "the error is logged and reported without its original message" do
    log = capture_log do
      report = assert_error_reported(PartnerApiBoundary::UnexpectedError) do
        call_boundary("/api/partner/events") { raise ArgumentError, SECRET }
      end

      assert_equal "partner-api", report.source
      assert_equal "ArgumentError", report.context[:error_class]
      assert_no_match "4000000000000001", report.error.message
      assert_no_match "ana@example.com", report.error.message
    end

    assert_match "[partner-api] unexpected ArgumentError", log
    assert_no_match "4000000000000001", log
  end

  test "other paths pass through untouched, errors included" do
    html = [ 502, { "content-type" => "text/html" }, [ "<h1>Bad Gateway</h1>" ] ]

    assert_equal html, call_boundary("/events/evt_abcdefghij") { html }
    assert_raises(ArgumentError) { call_boundary("/") { raise ArgumentError, "web" } }
  end

  test "API paths with invalid bytes or repeated slashes reach the app, with the bytes scrubbed" do
    json = ->(env) { [ 200, { "content-type" => "application/json" }, [ env["PATH_INFO"] ] ] }

    [
      [ "/api/partner/tickets/\xFF".b, "/api/partner/tickets/%EF%BF%BD" ],
      [ "/api/partner/tickets/\xFF".dup.force_encoding(Encoding::UTF_8), "/api/partner/tickets/%EF%BF%BD" ],
      [ "/api/partner/tickets/%FF", "/api/partner/tickets/%EF%BF%BD" ],
      [ "//api//partner/events", "//api//partner/events" ],
      [ "/api/partner", "/api/partner" ]
    ].each do |path, received|
      status, _headers, body = PartnerApiBoundary.new(json).call(env_for(path))
      assert_equal [ 200, [ received ] ], [ status, body ], path.inspect
    end
  end

  test "paths outside the API pass through untouched, invalid bytes included" do
    [ "/\xFF/api/partner".dup.force_encoding(Encoding::UTF_8), "/api/partnerx", "", nil ].each do |path|
      seen = :not_called
      PartnerApiBoundary.new(->(env) { seen = env["PATH_INFO"]; [ 204, {}, [] ] }).call(env_for(path))
      assert path.nil? ? seen.nil? : seen == path, "#{path.inspect} must not be treated as the API"
    end
  end

  private
    def env_for(path)
      Rack::MockRequest.env_for("/", input: StringIO.new(+"")).merge("PATH_INFO" => path)
    end

    def call_boundary(path, &app)
      PartnerApiBoundary.new(->(_env) { app.call }).call(env_for(path))
    end

    def capture_log
      output = StringIO.new
      logger = ActiveSupport::Logger.new(output)
      Rails.logger.broadcast_to(logger)
      yield
      output.string
    ensure
      Rails.logger.stop_broadcasting_to(logger)
    end
end
