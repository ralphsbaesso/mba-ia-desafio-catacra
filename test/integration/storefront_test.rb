require "test_helper"

class StorefrontTest < ActionDispatch::IntegrationTest
  def create_event(status: "published", **attrs)
    users(:organizer).events.create!(
      { name: "Evento", starts_at: Time.zone.local(2030, 1, 10, 20, 0), venue: "Bar do Zé", capacity: 3,
        price_cents: 123_456, status:, published_at: (Time.current if status != "draft") }.merge(attrs)
    )
  end

  test "storefront without events" do
    get root_path

    assert_response :success
    assert_select "p", "Nenhum evento disponível"
  end

  test "storefront lists published events ordered by date with formatted data" do
    later = create_event(name: "Depois", starts_at: Time.zone.local(2030, 2, 1, 21, 30))
    sooner = create_event(name: "Antes")

    get root_path

    assert_select ".event-card h3 a" do |links|
      assert_equal %w[Antes Depois], links.map(&:text)
    end
    assert_select "##{sooner.public_id}", text: %r{10/01/2030 às 20:00 · Bar do Zé}
    assert_select "##{sooner.public_id} .event-price", "R$ 1.234,56"
    assert_select "a[href=?]", event_path(later)
  end

  test "draft and cancelled events are not on the storefront and have no public page" do
    draft = create_event(status: "draft", name: "Rascunho Secreto")
    cancelled = create_event(status: "cancelled", name: "Cancelado Secreto", cancelled_at: Time.current)

    get root_path
    assert_no_match "Rascunho Secreto", response.body
    assert_no_match "Cancelado Secreto", response.body

    with_production_error_pages do
      [ draft, cancelled ].each do |event|
        get event_path(event)
        assert_response :not_found
        assert_no_match "Secreto", response.body
      end
    end
  end

  test "public page shows the event and renders the purchase partial" do
    event = create_event(name: "Show Público")

    partials = rendered_partials { get event_path(event) }

    assert_response :success
    assert_includes partials, "events/_purchase"
    assert_select "h1", "Show Público"
    assert_select ".event-details", text: /Bar do Zé/
    assert_select ".event-details dd", "R$ 1.234,56"
  end

  test "unknown or malformed public ids are a 404" do
    get event_path("evt_inexistent")
    assert_response :not_found

    get "/events/evt_%00abcdefgh"
    assert_response :not_found
  end

  test "a published event leaves the list once it starts but keeps its public page" do
    event = create_event(name: "Começando", starts_at: Time.zone.local(2030, 1, 10, 20, 0))

    travel_to Time.zone.local(2030, 1, 10, 19, 59) do
      get root_path
      assert_select ".event-card h3 a", "Começando"
    end

    travel_to Time.zone.local(2030, 1, 10, 20, 0) do
      get root_path
      assert_select ".event-card", count: 0
      assert_select "p", "Nenhum evento disponível"

      get event_path(event)
      assert_response :success
      assert_select "h1", "Começando"
    end
  end
end
