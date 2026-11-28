require "test_helper"

# Steps 2 to 16 of the evaluator flow (docs/challenge.md), where the features
# meet: storefront, partner API, check-in, cancellation and dashboard. Only
# HTTP (web and partner API) builds and reads the state; the seed accounts come
# from the real seed (step 1). The gateway delay is the moment the test runs
# the job of a given ticket (run_gateway_for); nothing sleeps.
#
# Each test runs one independent part of the flow: steps 2 to 11 share E1, so
# they run as consecutive blocks of a single test.
class EvaluatorFlowTest < ActionDispatch::IntegrationTest
  include EvaluatorFlowHelpers

  NEXT_MONTH = -> { 1.month.from_now.change(hour: 21) }

  setup do
    capture_io { Rails.application.load_seed }
  end

  test "steps 2 to 11: draft, publication, purchases, sold out, price change, dashboard, check-in and isolation" do
    organizer_a = session_as(:organizer_a)

    e1 = steps_2_to_4(organizer_a)
    tickets = steps_5_to_8(organizer_a, e1)
    steps_9_to_11(organizer_a, e1, tickets)
  end

  test "steps 12 to 14: cancellation seen by the partner API, the check-in and the dashboard" do
    organizer_a = session_as(:organizer_a)

    # Step 12
    e3 = organizer_a.create_event_via_form(name: "E3 Show", starts_at: NEXT_MONTH.call, capacity: 5, price: "50,00")
    organizer_a.publish_via_form(e3)
    organizer_a.open_management_page(e3)
    t5 = organizer_a.api_purchase(e3, "t5@example.com", "4000000000000003")
    t6 = organizer_a.api_purchase(e3, "t6@example.com", "4000000000000001")
    assert_equal [ "pending", "pending" ], [ t5["status"], t6["status"] ]
    organizer_a.run_gateway_for(t6["ticketId"])
    assert_equal "confirmed", organizer_a.api_ticket(t6["ticketId"])["status"]
    assert_equal "pending", organizer_a.api_ticket(t5["ticketId"])["status"]
    assert_equal 3, organizer_a.api_event(e3)["availableSeats"]

    organizer_a.post organizer_event_cancellation_path(e3)
    organizer_a.assert_response :see_other

    # Step 13
    assert_nil organizer_a.api_event(e3)
    visitor = visitor_session
    visitor.get root_path
    assert_no_match e3, visitor.response.body
    assert_no_match "E3 Show", visitor.response.body

    purchase = organizer_a.api_purchase(e3, "x@example.com", "4000000000000001")
    organizer_a.assert_response :not_found
    assert_equal({ "error" => "event_not_available" }, purchase)
    assert_equal "refunded", organizer_a.api_ticket(t6["ticketId"])["status"]
    assert_equal "cancelled", organizer_a.api_ticket(t5["ticketId"])["status"]

    organizer_a.open_management_page(e3)
    organizer_a.assert_select ".event-cancellation .flash-alert", /\AEste evento foi cancelado em /
    organizer_a.assert_select "input[name^='event[']", count: 0
    organizer_a.assert_select "form[action=?]", organizer_event_path(e3), count: 0
    organizer_a.update_via_form(e3, name: "Outro", starts_at: NEXT_MONTH.call, capacity: 5, price: "50,00")
    organizer_a.assert_response :unprocessable_content
    organizer_a.assert_select "h1", "E3 Show"

    # Step 14: the slow approval of T5 arrives after the cancellation
    organizer_a.run_gateway_for(t5["ticketId"])
    assert_equal "cancelled", organizer_a.api_ticket(t5["ticketId"])["status"]

    assert_equal "Evento cancelado", organizer_a.check_in_via_form(e3, t6["code"])
    organizer_a.assert_select ".event-cancellation .flash-alert", /\AEste evento foi cancelado em \d{2}\/\d{2}\/\d{4} às \d{2}:\d{2}\.\z/
    organizer_a.assert_select "#check-in-result", text: "Evento cancelado"
    organizer_a.assert_dashboard confirmed: 0, pending: 0, check_ins: 0, seats_available: 0,
                                 revenue: "R$ 0,00", refunded: 1
  end

  test "step 15: 30 purchases on a capacity-5 event, twice, give 5 x 202 and 25 x 409" do
    organizer_a = session_as(:organizer_a)

    %w[E4 E5].each do |name|
      event_id = organizer_a.create_event_via_form(name:, starts_at: NEXT_MONTH.call, capacity: 5, price: "10,00")
      organizer_a.publish_via_form(event_id)

      statuses = (1..30).map do |n|
        organizer_a.api_purchase(event_id, "carga#{n}@example.com", "4000000000000001")
        organizer_a.response.status
      end

      assert_equal({ 202 => 5, 409 => 25 }, statuses.tally, name)
      organizer_a.run_all_gateway_jobs
      organizer_a.open_management_page(event_id)
      organizer_a.assert_dashboard confirmed: 5, pending: 0, check_ins: 0, seats_available: 0,
                                   revenue: "R$ 50,00", refunded: 0
    end
  end

  test "step 16: missing or wrong key, invalid body and unknown ticket" do
    organizer_a = session_as(:organizer_a)
    event_id = organizer_a.create_event_via_form(name: "E16", starts_at: NEXT_MONTH.call, capacity: 2, price: "10,00")
    organizer_a.publish_via_form(event_id)
    ticket_id = organizer_a.api_purchase(event_id, "t16@example.com", "4000000000000001")["ticketId"]

    api = visitor_session
    [ nil, "chave-errada" ].each do |key|
      api.partner_get "/api/partner/events", key: key
      api.assert_api_error :unauthorized, "unauthorized"
      api.partner_purchase event_id, { buyerEmail: "x@example.com", cardNumber: "4000000000000001" }, key: key
      api.assert_api_error :unauthorized, "unauthorized"
      api.partner_get "/api/partner/tickets/#{ticket_id}", key: key
      api.assert_api_error :unauthorized, "unauthorized"
    end

    api.partner_purchase event_id, { buyerEmail: "x@example.com", cardNumber: "123" }
    api.assert_api_error :unprocessable_content, "invalid_request"
    api.partner_get "/api/partner/tickets/tkt_inexistente"
    api.assert_api_error :not_found, "ticket_not_found"
  end

  private
    def steps_2_to_4(organizer_a)
      # Step 2: draft out of the storefront and of the partner API
      e1 = organizer_a.create_event_via_form(name: "E1 Jazz", starts_at: NEXT_MONTH.call, capacity: 2, price: "100,00")
      assert_match(/\Aevt_[a-z0-9]{10}\z/, e1)
      visitor = visitor_session
      visitor.get root_path
      assert_no_match e1, visitor.response.body
      assert_nil organizer_a.api_event(e1)

      # Step 3: start date in the past is rejected
      assert_nil organizer_a.create_event_via_form(name: "Ontem", starts_at: 1.day.ago, capacity: 2, price: "100,00")
      organizer_a.assert_response :unprocessable_content
      organizer_a.get organizer_events_path
      assert_no_match "Ontem", organizer_a.response.body

      # Step 4: published, it shows up in both
      organizer_a.publish_via_form(e1)
      visitor.get root_path
      visitor.assert_select "##{e1}", text: /E1 Jazz/
      assert_equal [ 2, 10_000 ], organizer_a.api_event(e1).values_at("availableSeats", "priceCents")
      e1
    end

    def steps_5_to_8(organizer_a, e1)
      # Step 5: new participant buys on the storefront
      participant = visitor_session
      participant.post registration_path, params: { user: { name: "Nova Pessoa", email_address: "nova@example.com", password: "segredo123" } }
      participant.assert_response :redirect
      participant.post event_purchases_path(e1), params: { purchase: { card_number: "4000000000000001" } }
      participant.assert_redirected_to tickets_path
      participant.follow_redirect!
      participant.assert_select ".ticket-event", "E1 Jazz"
      participant.assert_select ".ticket-status", "pendente"
      c1 = participant.css_select(".ticket-code").first.text
      participant.run_all_gateway_jobs
      participant.get tickets_path
      participant.assert_select ".ticket-status", "confirmado"
      participant.assert_select ".ticket-code", c1

      # Step 6: slow declined card through the API
      t2 = organizer_a.api_purchase(e1, "t2@example.com", "4000000000000004")
      organizer_a.assert_response :accepted
      assert_equal "pending", t2["status"]
      assert_equal 0, organizer_a.api_event(e1)["availableSeats"]

      # Step 7: before the slow answer, sold out on both channels
      assert_equal({ "error" => "sold_out" }, organizer_a.api_purchase(e1, "t7@example.com", "4000000000000001"))
      organizer_a.assert_response :conflict
      participant.get event_path(e1)
      participant.assert_select ".purchase .sold-out", "Ingressos esgotados"
      participant.post event_purchases_path(e1), params: { purchase: { card_number: "4000000000000001" } }
      participant.follow_redirect!
      participant.assert_select ".flash-alert", "Ingressos esgotados"

      # Step 8: the decline frees the seat; T3 is confirmed
      organizer_a.run_gateway_for(t2["ticketId"])
      assert_equal "declined", organizer_a.api_ticket(t2["ticketId"])["status"]
      assert_equal 1, organizer_a.api_event(e1)["availableSeats"]
      t3 = organizer_a.api_purchase(e1, "t3@example.com", "4000000000000001")
      organizer_a.run_gateway_for(t3["ticketId"])
      assert_equal "confirmed", organizer_a.api_ticket(t3["ticketId"])["status"]

      { c1:, c2: t2["code"] }
    end

    def steps_9_to_11(organizer_a, e1, tickets)
      starts_at = NEXT_MONTH.call

      # Step 9: capacity below the occupied seats is rejected; price and capacity change
      organizer_a.update_via_form(e1, name: "E1 Jazz", starts_at:, capacity: 1, price: "100,00")
      organizer_a.assert_response :unprocessable_content
      organizer_a.update_via_form(e1, name: "E1 Jazz", starts_at:, capacity: 3, price: "150,00")
      organizer_a.assert_redirected_to organizer_event_path(e1)
      assert_equal [ 1, 15_000 ], organizer_a.api_event(e1).values_at("availableSeats", "priceCents")
      t4 = organizer_a.api_purchase(e1, "t4@example.com", "4000000000000001")
      organizer_a.run_gateway_for(t4["ticketId"])
      organizer_a.open_management_page(e1)
      organizer_a.assert_dashboard confirmed: 3, pending: 0, check_ins: 0, seats_available: 0,
                                   revenue: "R$ 350,00", refunded: 0

      # Step 10: the four check-in messages, then Check-ins 1
      assert_equal "Entrada liberada", organizer_a.check_in_via_form(e1, tickets[:c1])
      assert_equal "Ingresso já utilizado", organizer_a.check_in_via_form(e1, tickets[:c1])
      assert_equal "Ingresso não confirmado", organizer_a.check_in_via_form(e1, tickets[:c2])
      assert_equal "Ingresso inválido para este evento", organizer_a.check_in_via_form(e1, "ZZZZZZZZ")
      organizer_a.assert_dashboard confirmed: 3, pending: 0, check_ins: 1, seats_available: 0,
                                   revenue: "R$ 350,00", refunded: 0
      management_url = organizer_event_path(e1)

      # Step 11: organizer B, the seed participant and a visitor see nothing of E1
      organizer_b = session_as(:organizer_b)
      organizer_b.get organizer_events_path
      assert_no_e1_data(organizer_b, e1, tickets)
      with_production_error_pages do
        organizer_b.get management_url
        organizer_b.assert_response :not_found
        assert_no_e1_data(organizer_b, e1, tickets, id_in_url: true)
      end

      e2_id = organizer_b.create_event_via_form(name: "E2 Meetup", starts_at:, capacity: 1, price: "20,00")
      organizer_b.publish_via_form(e2_id)
      e2 = organizer_b.api_listing.find { |event| event["name"] == "E2 Meetup" }
      assert_equal [ e2_id, 2_000 ], e2.values_at("id", "priceCents")
      c3 = organizer_b.api_purchase(e2["id"], "c3@example.com", "4000000000000001")["code"]

      participant = session_as(:participant)
      with_production_error_pages do
        participant.get management_url
        participant.assert_response :not_found
        assert_no_e1_data(participant, e1, tickets, id_in_url: true)
      end

      visitor = visitor_session
      visitor.get management_url
      visitor.assert_redirected_to new_session_path(return_to: management_url)
      visitor.follow_redirect!
      assert_no_e1_data(visitor, e1, tickets, id_in_url: true)

      assert_equal "Ingresso inválido para este evento", organizer_a.check_in_via_form(e1, c3)
    end

    # No name, numbers or ticket codes of E1 (the id itself only counts outside the URL).
    def assert_no_e1_data(browser, e1, tickets, id_in_url: false)
      body = browser.response.body
      assert_no_match "E1 Jazz", body
      assert_no_match e1, body unless id_in_url
      tickets.each_value { |code| assert_no_match code, body }
      browser.assert_select "[data-dashboard]", count: 0
      browser.assert_select "#check-in-result", count: 0
    end
end
