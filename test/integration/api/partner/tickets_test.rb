require "test_helper"

class Api::Partner::TicketsTest < ActionDispatch::IntegrationTest
  test "shows a partner ticket with the exact fields" do
    event = create_event
    ticket = create_ticket(event:, status: "pending", channel: "partner")

    partner_get "/api/partner/tickets/#{ticket.public_id}"

    assert_response :ok
    assert_equal "application/json", response.media_type
    assert_equal(
      { "ticketId" => ticket.public_id, "code" => ticket.code, "eventId" => event.public_id,
        "status" => "pending", "checkedIn" => false },
      json_body
    )
  end

  test "shows a storefront ticket, checked in" do
    ticket = create_ticket(event: create_event, status: "confirmed", user: create_participant, checked_in_at: Time.current)

    partner_get "/api/partner/tickets/#{ticket.public_id}"

    assert_response :ok
    assert_equal [ "confirmed", true ], json_body.values_at("status", "checkedIn")
  end

  test "status follows the ticket after a cancellation" do
    ticket = create_ticket(event: create_event, status: "refunded")

    partner_get "/api/partner/tickets/#{ticket.public_id}"

    assert_equal "refunded", json_body["status"]
  end

  test "missing or malformed ticket answers 404 ticket_not_found" do
    [ "tkt_naoexiste", "tkt_abcdefghij", "%00", "%FF", "tkt_%00abcdefg", "x" * 300 ].each do |id|
      partner_get "/api/partner/tickets/#{id}"

      assert_api_error :not_found, "ticket_not_found"
    end
  end
end
