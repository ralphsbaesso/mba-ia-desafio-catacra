require "test_helper"

class OrganizerEventsTest < ActionDispatch::IntegrationTest
  setup do
    @organizer = users(:organizer)
    @other = User.create!(name: "Olga Outra", email_address: "olga@example.com", password: "segredo123", role: "organizer")
  end

  def event_params(**overrides)
    { name: "Show de Teste", starts_at: 30.days.from_now.strftime("%Y-%m-%dT20:00"), venue: "Bar do Zé",
      capacity: "2", price: "100,00" }.merge(overrides)
  end

  def create_event(organizer: @organizer, status: "draft", **attrs)
    organizer.events.create!(
      { name: "Evento Base", starts_at: 30.days.from_now, venue: "Bar do Zé", capacity: 3, price_cents: 15_000,
        status:, published_at: (Time.current if status != "draft") }.merge(attrs)
    )
  end

  test "organizer creates a draft and lands on its management page" do
    sign_in_as @organizer

    assert_difference -> { Event.count }, 1 do
      post organizer_events_path, params: { event: event_params }
    end

    event = Event.last
    assert_redirected_to organizer_event_path(event)
    assert_match %r{/organizer/events/evt_[a-z0-9]{10}\z}, response.location
    follow_redirect!
    assert_select "h1", "Show de Teste"
    assert_select ".event-status", "Rascunho"
    assert_select ".event-details", text: /Bar do Zé/
    assert_select ".event-details dd", "2"
    assert_select ".event-details dd", "R$ 100,00"
    assert_select "form[action=?] button, form[action=?] input[type=submit]",
                  organizer_event_publication_path(event), organizer_event_publication_path(event)
  end

  test "management page shows the public id of the event, also after it is cancelled" do
    sign_in_as @organizer
    %w[draft published cancelled].each do |status|
      event = create_event(status:, cancelled_at: (Time.current if status == "cancelled"))

      get organizer_event_path(event)

      assert_select ".event-public-id", "ID do evento: #{event.public_id}"
      assert_select ".event-public-id code#event-public-id", event.public_id
    end
  end

  test "new event form has the documented fields" do
    sign_in_as @organizer

    get new_organizer_event_path

    assert_response :success
    %w[name starts_at venue capacity price].each { |field| assert_select "input[name='event[#{field}]']" }
    assert_select "[name='event[status]']", count: 0
    assert_select "input[name='event[name]'][maxlength='255']:not([size])"
    assert_select "label[for='event_starts_at']", "Data e hora de início"
  end

  {
    "past date" => [ { starts_at: 1.day.ago.strftime("%Y-%m-%dT20:00") }, :starts_at ],
    "zero capacity" => [ { capacity: "0" }, :capacity ],
    "zero price" => [ { price: "0" }, :price ],
    "text price" => [ { price: "abc" }, :price ],
    "blank name" => [ { name: "" }, :name ],
    "huge capacity" => [ { capacity: "99999999999" }, :capacity ],
    "huge price" => [ { price: "99999999999" }, :price ],
    "invalid date" => [ { starts_at: "2030-13-45T99:99" }, :starts_at ],
    "array name" => [ { name: [ "a", "b" ] }, :name ],
    "hash capacity" => [ { capacity: { x: "1" } }, :capacity ],
    "null byte in venue" => [ { venue: "Bar\0" }, :venue ]
  }.each do |description, (overrides, field)|
    test "create rejects #{description} with a field message" do
      sign_in_as @organizer

      assert_no_difference -> { Event.count } do
        post organizer_events_path, params: { event: event_params(**overrides) }
      end

      assert_response :unprocessable_entity
      assert_includes response.body, %(id="event_#{field}_error")
    end
  end

  test "create with a non-hash event param is a 422" do
    sign_in_as @organizer

    assert_no_difference -> { Event.count } do
      post organizer_events_path, params: { event: "x" }
    end

    assert_response :unprocessable_entity
  end

  test "create ignores status and organizer from params" do
    sign_in_as @organizer

    post organizer_events_path, params: { event: event_params(status: "published", organizer_id: @other.id) }

    event = Event.last
    assert event.draft?
    assert_equal @organizer, event.organizer
  end

  test "organizer edits the event on its management page" do
    event = create_event
    sign_in_as @organizer

    patch organizer_event_path(event), params: { event: event_params(name: "Editado", capacity: "3", price: "150,00") }

    assert_redirected_to organizer_event_path(event)
    follow_redirect!
    assert_select "h1", "Editado"
    assert_select ".event-details dd", "3"
    assert_select ".event-details dd", "R$ 150,00"
  end

  {
    "past date" => [ { starts_at: 1.day.ago.strftime("%Y-%m-%dT20:00") }, :starts_at ],
    "zero capacity" => [ { capacity: "0" }, :capacity ],
    "negative price" => [ { price: "-5" }, :price ],
    "array price" => [ { price: [ "1" ] }, :price ],
    "null byte in starts_at" => [ { starts_at: "2030-01-10T20:00\0" }, :starts_at ]
  }.each do |description, (overrides, field)|
    test "update rejects #{description} and keeps the saved values" do
      event = create_event
      sign_in_as @organizer

      patch organizer_event_path(event), params: { event: event_params(**overrides) }

      assert_response :unprocessable_entity
      assert_includes response.body, %(id="event_#{field}_error")
      assert_includes response.body, "R$ 150,00"
      event.reload
      assert_equal [ "Evento Base", 3, 15_000 ], [ event.name, event.capacity, event.price_cents ]
    end
  end

  test "update ignores status from params" do
    event = create_event(status: "published")
    sign_in_as @organizer

    patch organizer_event_path(event), params: { event: event_params(status: "draft") }

    assert_redirected_to organizer_event_path(event)
    assert event.reload.published?
  end

  test "editing a past event is rejected" do
    event = create_event
    event.update_columns(starts_at: 1.day.ago)
    sign_in_as @organizer

    patch organizer_event_path(event), params: { event: event_params(starts_at: 1.day.ago.strftime("%Y-%m-%dT20:00")) }

    assert_response :unprocessable_entity
  end

  test "publishing a draft" do
    event = create_event
    sign_in_as @organizer

    post organizer_event_publication_path(event)

    assert_redirected_to organizer_event_path(event)
    assert event.reload.published?
    follow_redirect!
    assert_select ".event-status", "Publicado"
    assert_select "form[action=?]", organizer_event_publication_path(event), count: 0
  end

  test "publishing a published event shows an error and keeps it published" do
    event = create_event(status: "published")
    sign_in_as @organizer

    post organizer_event_publication_path(event)

    follow_redirect!
    assert_select ".flash-alert", "Evento já está publicado"
    assert event.reload.published?
  end

  test "publishing an event whose date has passed is rejected" do
    event = create_event
    event.update_columns(starts_at: 1.hour.ago)
    sign_in_as @organizer

    post organizer_event_publication_path(event)

    follow_redirect!
    assert_select ".flash-alert", /Data e hora de início deve ser no futuro/
    assert event.reload.draft?
  end

  test "a cancelled event is shown without form or publish button and cannot be edited" do
    event = create_event(status: "published")
    event.update_columns(status: "cancelled", cancelled_at: Time.current)
    sign_in_as @organizer

    get organizer_event_path(event)
    assert_select ".event-status", "Cancelado"
    assert_select "form[action=?]", organizer_event_path(event), count: 0
    assert_select "form[action=?]", organizer_event_publication_path(event), count: 0

    patch organizer_event_path(event), params: { event: event_params(name: "Outro") }
    assert_response :unprocessable_entity
    assert_select "[role=alert]", "Evento cancelado não pode ser editado"
    assert_equal "Evento Base", event.reload.name
  end

  test "management page renders the extension partials in order" do
    event = create_event
    sign_in_as @organizer

    partials = rendered_partials { get organizer_event_path(event) }

    assert_response :success
    assert_equal %w[organizer/events/_dashboard organizer/events/_check_in organizer/events/_cancellation],
                 partials.grep(/_(dashboard|check_in|cancellation)\z/)
  end

  test "list shows only the organizer's own events" do
    mine = create_event(name: "Meu Evento")
    create_event(organizer: @other, name: "Evento Alheio")
    sign_in_as @organizer

    get organizer_events_path

    assert_select "a[href=?]", organizer_event_path(mine), "Meu Evento"
    assert_no_match "Evento Alheio", response.body
  end

  test "another organizer's event is a 404 without its data" do
    event = create_event(organizer: @other, name: "Evento Alheio")
    sign_in_as @organizer

    with_production_error_pages { get organizer_event_path(event) }
    assert_response :not_found
    assert_no_match "Evento Alheio", response.body

    patch organizer_event_path(event), params: { event: event_params(name: "invadido") }
    assert_response :not_found

    post organizer_event_publication_path(event)
    assert_response :not_found

    event.reload
    assert_equal "Evento Alheio", event.name
    assert event.draft?
  end

  test "unknown or malformed event ids are a 404" do
    sign_in_as @organizer

    get organizer_event_path("evt_inexistent")
    assert_response :not_found
    get "/organizer/events/evt_%00abcdefgh"
    assert_response :not_found
  end

  test "participant gets 404 and visitor goes to login" do
    event = create_event

    get organizer_event_path(event)
    assert_redirected_to new_session_path(return_to: organizer_event_path(event))

    sign_in_as users(:participant)
    get organizer_events_path
    assert_response :not_found
    get organizer_event_path(event)
    assert_response :not_found
    assert_no_match "Evento Base", response.body
    post organizer_event_publication_path(event)
    assert_response :not_found
    assert event.reload.draft?
  end
end
