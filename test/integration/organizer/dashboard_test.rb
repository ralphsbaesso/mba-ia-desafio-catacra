require "test_helper"

class Organizer::DashboardTest < ActionDispatch::IntegrationTest
  setup do
    @organizer = users(:organizer)
    @event = create_event(organizer: @organizer, capacity: 5, price_cents: 10_000)
  end

  def event_params(**overrides)
    { name: @event.name, starts_at: @event.starts_at.strftime("%Y-%m-%dT%H:%M"), venue: @event.venue,
      capacity: @event.capacity.to_s, price: "100,00" }.merge(overrides)
  end

  def buy(card)
    Tickets::Purchase.call(event_public_id: @event.public_id, buyer_email: "f08@example.com", card_number: card,
                           channel: "storefront")
  end

  test "management page shows the dashboard with the exact labels and keys" do
    sign_in_as @organizer

    get organizer_event_path(@event)

    assert_response :success
    assert_select "section.dashboard h2", "Painel"
    labels = css_select("section.dashboard dt").map { |dt| dt.text.strip }
    assert_equal PainelHelpers::DASHBOARD_LABELS, labels
    PainelHelpers::DASHBOARD_LABELS.zip(PainelHelpers::DASHBOARD_KEYS).each do |label, key|
      assert_select "section.dashboard div", text: /#{label}/ do
        assert_select "dt", label
        assert_select "dd[data-dashboard=?]", key
      end
    end
    assert_dashboard confirmed: 0, pending: 0, check_ins: 0, seats_available: 5, revenue: "R$ 0,00", refunded: 0
  end

  test "dashboard appears on a draft event" do
    draft = create_event(organizer: @organizer, status: "draft", capacity: 7)
    sign_in_as @organizer

    get organizer_event_path(draft)

    assert_dashboard confirmed: 0, pending: 0, check_ins: 0, seats_available: 7, revenue: "R$ 0,00", refunded: 0
  end

  test "numbers follow the ticket states, revenue uses each ticket price" do
    create_ticket(event: @event, status: "confirmed", price_cents: 10_000, checked_in_at: Time.current)
    create_ticket(event: @event, status: "confirmed", price_cents: 15_000, channel: "partner")
    create_ticket(event: @event, status: "pending", price_cents: 15_000)
    create_ticket(event: @event, status: "declined", price_cents: 15_000)
    create_ticket(event: @event, status: "cancelled", price_cents: 15_000)
    sign_in_as @organizer

    get organizer_event_path(@event)

    assert_select "[data-dashboard=revenue]", text: "R$ 250,00"
    assert_dashboard confirmed: 2, pending: 1, check_ins: 1, seats_available: 2, revenue: "R$ 250,00", refunded: 0
  end

  test "real purchases: one confirmed, one pending and one declined" do
    perform_enqueued_jobs do
      buy("4000000000000001")
      buy("4000000000000002")
    end
    buy("4000000000000003")
    sign_in_as @organizer

    get organizer_event_path(@event)

    assert_dashboard confirmed: 1, pending: 1, check_ins: 0, seats_available: 3, revenue: "R$ 100,00", refunded: 0
  end

  test "cancelled event shows refunds, no revenue and no seats" do
    create_ticket(event: @event, status: "refunded", checked_in_at: Time.current)
    create_ticket(event: @event, status: "refunded")
    create_ticket(event: @event, status: "cancelled")
    @event.update_columns(status: "cancelled", cancelled_at: Time.current)
    sign_in_as @organizer

    get organizer_event_path(@event)

    assert_response :success
    assert_dashboard confirmed: 0, pending: 0, check_ins: 0, seats_available: 0, revenue: "R$ 0,00", refunded: 2
  end

  test "seats available follow a capacity edit" do
    create_ticket(event: @event, status: "confirmed")
    sign_in_as @organizer

    patch organizer_event_path(@event), params: { event: event_params(capacity: "8") }
    follow_redirect!

    assert_dashboard confirmed: 1, pending: 0, check_ins: 0, seats_available: 7, revenue: "R$ 100,00", refunded: 0
  end

  test "an invalid edit re-renders the dashboard with the saved numbers" do
    create_ticket(event: @event, status: "confirmed")
    create_ticket(event: @event, status: "pending")
    sign_in_as @organizer

    patch organizer_event_path(@event), params: { event: event_params(capacity: "1", name: "") }

    assert_response :unprocessable_entity
    assert_dashboard confirmed: 1, pending: 1, check_ins: 0, seats_available: 3, revenue: "R$ 100,00", refunded: 0
  end

  test "another organizer gets 404 without any dashboard number" do
    create_ticket(event: @event, status: "confirmed")
    sign_in_as create_organizer

    with_production_error_pages { get organizer_event_path(@event) }

    assert_response :not_found
    assert_no_dashboard
    assert_no_match "R$ 100,00", response.body
  end

  test "participant gets 404 without any dashboard number" do
    sign_in_as users(:participant)

    with_production_error_pages { get organizer_event_path(@event) }

    assert_response :not_found
    assert_no_dashboard
  end

  test "visitor is sent to the login page" do
    get organizer_event_path(@event)

    assert_redirected_to new_session_path(return_to: organizer_event_path(@event))
    assert_no_dashboard
  end
end
