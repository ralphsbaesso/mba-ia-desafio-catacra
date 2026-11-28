require "test_helper"

# The 8 KB limit of the purchase body holds whatever Content-Length says. The
# requests go through the whole Rack stack with a hand-built env, because the
# integration session always sets Content-Length from the body.
class Api::Partner::BodyLimitTest < ActionDispatch::IntegrationTest
  LIMIT = Api::Partner::PurchasesController::MAX_BODY_BYTES

  setup do
    @event = create_event(capacity: 5)
  end

  test "a body of exactly the limit is read and accepted" do
    body = body_of_size(LIMIT)

    status, json = raw_purchase(body)

    assert_equal [ 202, "pending" ], [ status, JSON.parse(json)["status"] ]
  end

  test "a body one byte above the limit answers 422 invalid_request" do
    assert_no_difference -> { Ticket.count } do
      status, json = raw_purchase(body_of_size(LIMIT + 1))

      assert_equal [ 422, '{"error":"invalid_request"}' ], [ status, json ]
    end
  end

  test "without Content-Length a body above the limit answers 422 and one within it is accepted" do
    assert_no_difference -> { Ticket.count } do
      status, json = raw_purchase(body_of_size(1.megabyte), content_length: nil)

      assert_equal [ 422, '{"error":"invalid_request"}' ], [ status, json ]
    end

    status, _json = raw_purchase(body_of_size(LIMIT), content_length: nil)
    assert_equal 202, status
  end

  test "a Content-Length smaller than the real body does not lift the limit" do
    with_stubbed(JSON, :parse, ->(*) { flunk "JSON.parse must not run" }) do
      assert_no_difference -> { Ticket.count } do
        status, json = raw_purchase(body_of_size(1.megabyte), content_length: "100")

        assert_equal [ 422, '{"error":"invalid_request"}' ], [ status, json ]
      end
    end
  end

  private
    # A valid purchase JSON padded to exactly +size+ bytes.
    def body_of_size(size)
      base = purchase_body.merge(padding: "")
      padding = size - base.to_json.bytesize
      json = base.merge(padding: "x" * padding).to_json
      assert_equal size, json.bytesize
      json
    end

    # Sends the purchase straight to the Rack app and returns the status and the
    # raw response body; +content_length+ nil drops the header.
    def raw_purchase(body, content_length: body.bytesize.to_s)
      env = Rack::MockRequest.env_for("/api/partner/events/#{@event.public_id}/purchases",
                                      method: "POST", input: StringIO.new(body), "CONTENT_TYPE" => "application/json",
                                      "HTTP_X_API_KEY" => ApiParceirosHelpers::PARTNER_KEY)
      content_length ? env["CONTENT_LENGTH"] = content_length : env.delete("CONTENT_LENGTH")

      status, _headers, response_body = Rails.application.call(env)
      chunks = []
      response_body.each { |chunk| chunks << chunk }
      response_body.close if response_body.respond_to?(:close)
      [ status, chunks.join ]
    end
end
