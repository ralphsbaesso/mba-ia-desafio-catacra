require "test_helper"

class Api::Partner::AuthenticationTest < ActionDispatch::IntegrationTest
  ROUTES = [
    [ :get, "/api/partner/events" ],
    [ :post, "/api/partner/events/evt_x/purchases" ],
    [ :get, "/api/partner/tickets/tkt_x" ]
  ].freeze

  test "the three routes answer 401 without key, with an empty key and with a wrong key" do
    ROUTES.each do |verb, path|
      [ {}, { "X-Api-Key" => "" }, { "X-Api-Key" => "errada" } ].each do |headers|
        public_send(verb, path, headers:)

        assert_api_error :unauthorized, "unauthorized"
      end
    end
  end

  test "the key header name is case insensitive" do
    get "/api/partner/events", headers: { "x-api-key" => ApiParceirosHelpers::PARTNER_KEY }

    assert_response :ok
  end

  test "the key is checked before the body: invalid or malformed body without key is 401" do
    event = create_event

    [ { buyerEmail: "x", cardNumber: "1" }.to_json, "{isto nao e json", "" ].each do |body|
      assert_no_difference -> { Ticket.count } do
        partner_purchase event.public_id, body, key: nil
      end

      assert_api_error :unauthorized, "unauthorized"
    end
  end

  test "no session cookie is issued" do
    partner_get "/api/partner/events"

    assert_nil response.headers["Set-Cookie"]
  end

  test "unknown routes under /api/partner answer JSON 404" do
    partner_get "/api/partner/nada"
    assert_api_error :not_found, "not_found"

    delete "/api/partner/events", headers: partner_headers
    assert_api_error :not_found, "not_found"
  end
end
