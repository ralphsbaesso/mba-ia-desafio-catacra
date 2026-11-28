# Helpers of the evaluator flow test (F09). Everything goes through HTTP, web
# and partner API; the only direct call is running the gateway job of a given
# ticket with the Active Job helpers, which stands for the gateway delay.
# Included only by EvaluatorFlowTest.
module EvaluatorFlowHelpers
  SEED_PASSWORD = "catraca123".freeze
  SEED_ACCOUNTS = {
    organizer_a: "organizador.a@catraca.test",
    organizer_b: "organizador.b@catraca.test",
    participant: "participante@catraca.test"
  }.freeze

  # A new integration session (cookies of its own) logged in as a seed account.
  def session_as(profile)
    open_session.tap { |browser| browser.sign_in_via_form(SEED_ACCOUNTS.fetch(profile), SEED_PASSWORD) }
  end

  # A new integration session with no login.
  def visitor_session
    open_session
  end

  def sign_in_via_form(email, password)
    post session_path, params: { email_address: email, password: }
    assert_response :redirect
    follow_redirect! while response.redirect?
    assert_response :success
  end

  # Fills the new event form; returns the public id read from the redirect
  # (nil when the form is rejected).
  def create_event_via_form(name:, starts_at:, capacity:, price:, venue: "Porão")
    post organizer_events_path, params: { event: event_form(name:, starts_at:, capacity:, price:, venue:) }
    response.location&.then { |location| location[%r{/organizer/events/(evt_[a-z0-9]{10})\z}, 1] }
  end

  def publish_via_form(event_id)
    post organizer_event_publication_path(event_id)
    assert_redirected_to organizer_event_path(event_id)
  end

  def update_via_form(event_id, **fields)
    patch organizer_event_path(event_id), params: { event: event_form(**fields) }
  end

  def event_form(name:, starts_at:, capacity:, price:, venue: "Porão")
    { name:, starts_at: starts_at.strftime("%Y-%m-%dT%H:%M"), venue:, capacity: capacity.to_s, price: }
  end

  # Partner API purchase; returns the parsed JSON body. The gateway job it
  # enqueued (if any) is kept under its ticketId, for run_gateway_for.
  def api_purchase(event_id, buyer_email, card_number)
    before = enqueued_jobs.size
    partner_purchase event_id, { buyerEmail: buyer_email, cardNumber: card_number }
    body = json_body
    if body["ticketId"]
      jobs = enqueued_jobs.drop(before).select { |job| job[:job] == GatewayResponseJob }
      assert_equal 1, jobs.size, "expected one gateway job for #{body["ticketId"]}"
      gateway_jobs[body["ticketId"]] = jobs.first[:args].first
    end
    body
  end

  def api_ticket(ticket_id)
    partner_get "/api/partner/tickets/#{ticket_id}"
    assert_response :ok
    json_body
  end

  def api_listing
    partner_get "/api/partner/events"
    assert_response :ok
    json_body
  end

  def api_event(event_id)
    api_listing.find { |event| event["id"] == event_id }
  end

  # The gateway answer "arrives" for that ticket only.
  def run_gateway_for(ticket_id)
    handle = gateway_jobs.fetch(ticket_id)
    performed = perform_enqueued_jobs(only: ->(job) { job[:job] == GatewayResponseJob && job[:args].first == handle })
    assert_equal 1, performed, "expected one gateway job for #{ticket_id}"
  end

  # Gateway answers of the storefront purchases, which only show a ticket in "Meus ingressos".
  def run_all_gateway_jobs
    perform_enqueued_jobs(only: GatewayResponseJob)
  end

  def gateway_jobs
    @gateway_jobs ||= {}
  end

  # Check-in through the management page; returns the text inside #check-in-result.
  def check_in_via_form(event_id, code)
    post organizer_event_check_ins_path(event_id), params: { check_in: { code: } }
    assert_redirected_to organizer_event_path(event_id)
    follow_redirect!
    check_in_result_text
  end

  def open_management_page(event_id)
    get organizer_event_path(event_id)
    assert_response :ok
  end
end
