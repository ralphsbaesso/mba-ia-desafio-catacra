require "test_helper"

class Api::Partner::PurchasesTest < ActionDispatch::IntegrationTest
  setup do
    @event = create_event(capacity: 2, price_cents: 10_000)
  end

  test "valid purchase answers 202 with a pending ticket without owner and enqueues the gateway job" do
    assert_difference -> { @event.tickets.count }, 1 do
      partner_purchase @event.public_id, purchase_body
    end

    assert_response :accepted
    assert_equal "application/json", response.media_type
    ticket = @event.tickets.last
    assert_equal({ "ticketId" => ticket.public_id, "code" => ticket.code, "status" => "pending" }, json_body)
    assert_match(/\Atkt_/, json_body["ticketId"])
    assert_equal 8, json_body["code"].length
    assert_equal [ nil, "partner", "ana@example.com", "0001", 10_000 ],
                 [ ticket.user_id, ticket.channel, ticket.buyer_email, ticket.card_last4, ticket.price_cents ]
    assert_enqueued_with(job: GatewayResponseJob, args: [ ticket.id, true ])
  end

  test "the gateway confirms the ticket, visible on the ticket route" do
    perform_enqueued_jobs { partner_purchase @event.public_id, purchase_body }
    ticket_id = json_body["ticketId"]

    partner_get "/api/partner/tickets/#{ticket_id}"

    assert_equal "confirmed", json_body["status"]
  end

  test "body is read as JSON whatever the content type, and extra fields are ignored" do
    @event.update_columns(capacity: 10)
    [ nil, "text/plain", "application/x-www-form-urlencoded" ].each do |content_type|
      partner_purchase @event.public_id, purchase_body.merge(extra: 1), content_type: content_type

      assert_response :accepted
    end
  end

  test "an API purchase does not show in Meus ingressos even with a matching email" do
    participant = create_participant
    partner_purchase @event.public_id, purchase_body(buyer_email: participant.email_address)

    sign_in_as participant
    get tickets_path

    assert_response :ok
    assert_not_includes response.body, @event.tickets.last.code
  end

  test "invalid bodies answer 422 invalid_request and create nothing" do
    bodies = [
      purchase_body(card_number: "123"),
      { buyerEmail: "ana@example.com" },
      { cardNumber: VALID_CARD },
      purchase_body(buyer_email: "sem-arroba"),
      purchase_body(buyer_email: nil),
      purchase_body(card_number: nil),
      purchase_body(card_number: 4_000_000_000_000_001),
      purchase_body(buyer_email: 123),
      purchase_body(buyer_email: [ "a@b.com" ]),
      purchase_body(buyer_email: {}),
      purchase_body(buyer_email: true),
      purchase_body(card_number: true),
      purchase_body(card_number: [ VALID_CARD ]),
      purchase_body(card_number: "4000 0000 0000 0001"),
      purchase_body(card_number: "40000000000000011"),
      purchase_body(buyer_email: "a\u0000@example.com"),
      "{isto nao e json",
      '{"buyerEmail":"ana@example.com","cardNumber":"4000000000000009"',
      "[1,2]",
      "null",
      '"texto"',
      "",
      "\xFF\xFE{}".b,
      "[" * 500
    ]

    bodies.each do |body|
      assert_no_difference -> { Ticket.count } do
        partner_purchase @event.public_id, body
      end

      assert_api_error :unprocessable_content, "invalid_request"
    end
  end

  test "a body above 8 KB answers 422 invalid_request without being parsed" do
    big = purchase_body.merge(padding: "x" * 1.megabyte).to_json

    with_stubbed(JSON, :parse, ->(*) { flunk "JSON.parse must not run" }) do
      assert_no_difference -> { Ticket.count } do
        partner_purchase @event.public_id, big
      end
    end

    assert_api_error :unprocessable_content, "invalid_request"

    partner_purchase @event.public_id, purchase_body.merge(padding: "x" * 7.kilobytes)
    assert_response :accepted
  end

  test "event not available answers 404 for missing, draft, cancelled and malformed ids" do
    draft = create_event(status: "draft")
    cancelled = create_event(status: "cancelled")

    [ "evt_naoexiste", "evt_abcdefghij", draft.public_id, cancelled.public_id, "%00", "%FF" ].each do |id|
      partner_purchase id, purchase_body

      assert_api_error :not_found, "event_not_available"
    end
  end

  test "sold out answers 409 when pending and confirmed tickets fill the event" do
    create_ticket(event: @event, status: "pending")
    create_ticket(event: @event, status: "confirmed")

    assert_no_difference -> { Ticket.count } do
      partner_purchase @event.public_id, purchase_body
    end

    assert_api_error :conflict, "sold_out"
  end

  test "a declined ticket frees its seat" do
    create_ticket(event: @event, status: "confirmed")
    create_ticket(event: @event, status: "declined")

    partner_purchase @event.public_id, purchase_body

    assert_response :accepted
  end

  test "error order: invalid body before missing event, event before seats, key before everything" do
    partner_purchase "evt_naoexiste", { buyerEmail: "x", cardNumber: "1" }
    assert_api_error :unprocessable_content, "invalid_request"

    partner_purchase "evt_naoexiste", "{isto nao e json"
    assert_api_error :unprocessable_content, "invalid_request"

    full_draft = create_event(status: "draft", capacity: 1)
    create_ticket(event: full_draft, status: "pending")
    partner_purchase full_draft.public_id, purchase_body
    assert_api_error :not_found, "event_not_available"

    partner_purchase "evt_naoexiste", { buyerEmail: "x", cardNumber: "1" }, key: nil
    assert_api_error :unauthorized, "unauthorized"

    partner_purchase "evt_naoexiste", "{isto nao e json", key: "errada"
    assert_api_error :unauthorized, "unauthorized"
  end

  test "hostile form, multipart and query input never yields 400 or 5xx" do
    partner_purchase @event.public_id, "a=%&b[=1&_method=DELETE", content_type: "application/x-www-form-urlencoded"
    assert_api_error :unprocessable_content, "invalid_request"

    partner_purchase @event.public_id, "garbage", content_type: "multipart/form-data; boundary=x"
    assert_api_error :unprocessable_content, "invalid_request"

    partner_post "/api/partner/events/#{@event.public_id}/purchases?a=%&b[=1", purchase_body
    assert_response :accepted

    get "/api/partner/events?y[]=1&y[a]=2", headers: partner_headers(content_type: nil)
    assert_response :ok
  end

  test "the card number never reaches the log, not even in a malformed body" do
    malformed_card = "4000000000000009"
    form_card = "4000000000000007"

    logs = capture_logs do
      partner_purchase @event.public_id, purchase_body
      partner_purchase @event.public_id, %({"buyerEmail":"ana@example.com","cardNumber":"#{malformed_card}")
      partner_purchase @event.public_id, "cardNumber=#{form_card}&buyerEmail=a%40b.com",
                       content_type: "application/x-www-form-urlencoded"
      partner_purchase @event.public_id, %({"buyerEmail":"ana@example.com","cardNumber":"#{form_card}"}),
                       content_type: "application/x-www-form-urlencoded"
    end

    assert_match "Api::Partner::PurchasesController#create", logs
    [ VALID_CARD, malformed_card, form_card ].each { |card| assert_not_includes logs, card }
  end

  test "an unexpected error answers 500 internal_error in JSON" do
    with_stubbed(Tickets::Purchase, :call, ->(**) { raise "boom 4000000000000001" }) do
      logs = capture_logs { partner_purchase @event.public_id, purchase_body }

      assert_api_error :internal_server_error, "internal_error"
      assert_not_includes logs, VALID_CARD
    end
  end
end
