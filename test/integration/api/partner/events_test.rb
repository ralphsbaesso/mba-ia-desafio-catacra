require "test_helper"

class Api::Partner::EventsTest < ActionDispatch::IntegrationTest
  test "empty list answers 200 []" do
    partner_get "/api/partner/events"

    assert_response :ok
    assert_equal "application/json", response.media_type
    assert_equal [], json_body
  end

  test "lists only published events, ordered by start, with the exact fields and types" do
    organizer = create_organizer
    later = create_event(organizer:, name: "Depois", starts_at: Time.zone.parse("2030-12-06 21:00"), capacity: 3)
    sooner = create_event(organizer:, name: "Jazz no Porão", starts_at: Time.zone.parse("2030-12-05 21:00"),
                          capacity: 4, price_cents: 12_345)
    create_event(organizer:, status: "draft")
    create_event(organizer:, status: "cancelled")

    partner_get "/api/partner/events"

    assert_response :ok
    assert_equal [ sooner.public_id, later.public_id ], json_body.map { |event| event["id"] }
    assert_equal(
      { "id" => sooner.public_id, "name" => "Jazz no Porão", "startsAt" => "2030-12-05T21:00:00-03:00",
        "priceCents" => 12_345, "availableSeats" => 4 },
      json_body.first
    )
  end

  test "availableSeats discounts pending and confirmed tickets only (R05)" do
    event = create_event(capacity: 5)
    create_ticket(event:, status: "pending")
    create_ticket(event:, status: "confirmed")
    create_ticket(event:, status: "declined")
    full = create_event(capacity: 1)
    create_ticket(event: full, status: "confirmed")

    partner_get "/api/partner/events"

    seats = json_body.to_h { |item| [ item["id"], item["availableSeats"] ] }
    assert_equal({ event.public_id => 3, full.public_id => 0 }, seats)
  end
end
