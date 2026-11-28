require "test_helper"

class OrganizerCapacityTest < ActionDispatch::IntegrationTest
  setup do
    @organizer = users(:organizer)
    @event = create_event(organizer: @organizer, capacity: 3, price_cents: 10_000)
    create_ticket(event: @event, status: "confirmed")
    create_ticket(event: @event, status: "pending")
    create_ticket(event: @event, status: "declined")
    sign_in_as @organizer
  end

  def edit(capacity:, price: "100,00")
    patch organizer_event_path(@event), params: {
      event: { name: @event.name, starts_at: @event.starts_at.strftime("%Y-%m-%dT%H:%M"), venue: @event.venue,
               capacity: capacity.to_s, price: }
    }
  end

  test "capacity below the occupied seats is rejected with a message" do
    edit(capacity: 1)

    assert_response :unprocessable_entity
    assert_match "Lotação não pode ser menor que as vagas ocupadas", response.body
    assert_equal 3, @event.reload.capacity
  end

  test "capacity equal to or above the occupied seats is accepted" do
    edit(capacity: 2)
    assert_redirected_to organizer_event_path(@event)
    assert_equal 2, @event.reload.capacity

    edit(capacity: 5, price: "150,00")
    assert_equal [ 5, 15_000 ], [ @event.reload.capacity, @event.price_cents ]
  end
end
