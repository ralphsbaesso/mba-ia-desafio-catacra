require "test_helper"

class Organizer::CancellationsTest < ActionDispatch::IntegrationTest
  setup do
    @organizer = users(:organizer)
    @event = create_event(organizer: @organizer, name: "Show Cancelável")
  end

  test "the owner cancels a published event and sees the notice" do
    tickets = create_tickets_in_every_status(@event)
    sign_in_as @organizer

    post organizer_event_cancellation_path(@event)

    assert_redirected_to organizer_event_path(@event)
    follow_redirect!
    assert_select ".flash-notice", /Este evento foi cancelado/
    assert_select ".event-cancellation", /Este evento foi cancelado/
    assert_no_match "Evento cancelado", response.body
    assert @event.reload.cancelled?
    assert_equal %w[cancelled refunded declined], tickets.values.map { |ticket| ticket.reload.status }
  end

  test "the management page shows the cancel button with confirmation only for a published event" do
    sign_in_as @organizer

    get organizer_event_path(@event)
    assert_select "form[action=?][data-turbo-confirm]", organizer_event_cancellation_path(@event) do
      assert_select "button", "Cancelar evento"
    end
    assert_no_match "Este evento foi cancelado", response.body

    draft = create_event(organizer: @organizer, status: "draft")
    get organizer_event_path(draft)
    assert_no_match "Cancelar evento", response.body
    assert_select "form[action=?]", organizer_event_cancellation_path(draft), count: 0
  end

  test "a cancelled event has no edit form, publish or cancel button and refuses every change" do
    sign_in_as @organizer
    post organizer_event_cancellation_path(@event)

    get organizer_event_path(@event)
    assert_select "form[action=?]", organizer_event_path(@event), count: 0
    assert_select "form[action=?]", organizer_event_publication_path(@event), count: 0
    assert_select "form[action=?]", organizer_event_cancellation_path(@event), count: 0
    assert_no_match "Cancelar evento", response.body
    assert_no_match "Publicar", response.body

    patch organizer_event_path(@event), params: { event: { name: "Outro", starts_at: 40.days.from_now.strftime("%Y-%m-%dT%H:%M"),
                                                           venue: "Outro", capacity: "10", price: "10" } }
    assert_response :unprocessable_entity
    post organizer_event_publication_path(@event)
    assert_redirected_to organizer_event_path(@event)
    cancelled_at = @event.reload.cancelled_at

    post organizer_event_cancellation_path(@event)
    assert_redirected_to organizer_event_path(@event)
    follow_redirect!
    assert_select ".flash-notice", "Este evento já foi cancelado."
    assert_select ".flash-alert", text: /não pode ser cancelado|Só é possível/, count: 0

    @event.reload
    assert @event.cancelled?
    assert_equal "Show Cancelável", @event.name
    assert_equal cancelled_at, @event.cancelled_at
  end

  test "a draft cannot be cancelled through the route" do
    draft = create_event(organizer: @organizer, status: "draft")
    sign_in_as @organizer

    post organizer_event_cancellation_path(draft)

    assert_redirected_to organizer_event_path(draft)
    assert_equal "Só é possível cancelar um evento publicado.", flash[:alert]
    assert_nil flash[:notice]
    assert draft.reload.draft?
  end

  test "another organizer gets 404 and nothing changes" do
    sign_in_as create_organizer

    with_production_error_pages do
      get organizer_event_path(@event)
      assert_response :not_found
      assert_no_match "Show Cancelável", response.body

      post organizer_event_cancellation_path(@event)
      assert_response :not_found
      assert_no_match "Show Cancelável", response.body
    end
    assert @event.reload.published?
  end

  test "a participant gets 404 and nothing changes" do
    sign_in_as users(:participant)

    with_production_error_pages { post organizer_event_cancellation_path(@event) }

    assert_response :not_found
    assert_no_match "Show Cancelável", response.body
    assert @event.reload.published?
  end

  test "a visitor is sent to the login page and nothing changes" do
    post organizer_event_cancellation_path(@event)

    assert_response :redirect
    assert_match %r{/session/new}, response.location
    assert @event.reload.published?
  end

  test "unknown or malformed event ids are a 404" do
    sign_in_as @organizer

    post organizer_event_cancellation_path("evt_inexistent")
    assert_response :not_found
    post "/organizer/events/evt_%00abcdefgh/cancellation"
    assert_response :not_found
  end

  test "a cancelled event leaves the storefront, its public page is a 404 and it accepts no purchase" do
    get root_path
    assert_match "Show Cancelável", response.body

    sign_in_as @organizer
    post organizer_event_cancellation_path(@event)

    get root_path
    assert_no_match "Show Cancelável", response.body
    get event_path(@event)
    assert_response :not_found

    sign_in_as users(:participant)
    assert_no_difference -> { Ticket.count } do
      post event_purchases_path(@event), params: { purchase: { card_number: "4000000000000001" } }
    end
    assert_equal 0, @event.reload.seats_available
  end
end
