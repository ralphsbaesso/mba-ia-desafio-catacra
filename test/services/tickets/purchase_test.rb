require "test_helper"

class Tickets::PurchaseTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  CARD = "4000000000000001".freeze

  setup do
    @event = create_event(capacity: 2, price_cents: 12_345)
    @buyer = create_participant
  end

  def purchase(event_public_id: @event.public_id, buyer_email: "ana@example.com", card_number: CARD, channel: "storefront", user: nil)
    Tickets::Purchase.call(event_public_id:, buyer_email:, card_number:, channel:, user:)
  end

  test "success creates a pending ticket with the current price and the last four digits only" do
    result = purchase(user: @buyer)

    assert result.success?
    assert_nil result.error
    ticket = result.ticket
    assert ticket.persisted?
    assert ticket.pending?
    assert_equal [ @event, @buyer, "ana@example.com", "storefront", 12_345, "0001" ],
                 [ ticket.event, ticket.user, ticket.buyer_email, ticket.channel, ticket.price_cents, ticket.card_last4 ]
    assert_not_includes Ticket.column_names, "card_number"
    assert_no_match CARD, ticket.attributes.values.join(" ")
  end

  test "partner purchase has no user" do
    result = purchase(channel: "partner")

    assert result.success?
    assert_nil result.ticket.user
  end

  test "enqueues the gateway job with the gateway answer and delay" do
    response = PaymentGateway::Simulated::Response.new(approved: false, delay: 3.0)

    freeze_time do
      with_stubbed(PaymentGateway::Simulated, :response_for, ->(_card) { response }) do
        ticket = purchase(card_number: "4000000000000002").ticket
        assert_enqueued_with(job: GatewayResponseJob, args: [ ticket.id, false ], at: 3.seconds.from_now)
      end
    end
  end

  test "the enqueued job confirms the ticket" do
    ticket = perform_enqueued_jobs { purchase.ticket }

    assert ticket.reload.confirmed?
  end

  test "price change applies only to later purchases" do
    first = purchase.ticket
    @event.update_columns(price_cents: 15_000)
    second = purchase.ticket

    assert_equal [ 12_345, 15_000 ], [ first.reload.price_cents, second.price_cents ]
  end

  test "invalid cards are rejected before creating a ticket" do
    [ "123", "4000 0000 0000 0001", "400000000000000a", "400000000000001", "40000000000000011", "", "4000000000000001\n",
      "400000000000\u00000001", "４０００００００００００００01" ].each do |card|
      assert_no_difference -> { Ticket.count } do
        assert_equal :invalid_request, purchase(card_number: card).error, card.inspect
      end
    end
    assert_no_enqueued_jobs
  end

  test "values that are not strings are invalid requests, without raising" do
    [ 123, [ "a@b.com" ], {}, true, nil, 4_000_000_000_000_001, ActionController::Parameters.new(a: 1) ].each do |value|
      assert_equal :invalid_request, purchase(buyer_email: value).error, value.inspect
      assert_equal :invalid_request, purchase(card_number: value).error, value.inspect
    end
    assert_equal 0, Ticket.count
  end

  test "hostile emails and channels are invalid requests" do
    [ "", "not-an-email", "a@b.com\u0000", "#{"a" * 250}@example.com", "#{"a" * 100_000}@b.com",
      "a@b.com\n", "\xFF@b.com".dup.force_encoding("UTF-8") ].each do |email|
      assert_equal :invalid_request, purchase(buyer_email: email).error, email.inspect.first(40)
    end
    [ "web", nil, :storefront, "" ].each do |channel|
      assert_equal :invalid_request, purchase(channel:).error, channel.inspect
    end
    assert_equal 0, Ticket.count
  end

  test "event not available: missing, draft, cancelled or malformed id" do
    draft = create_event(status: "draft")
    cancelled = create_event(status: "cancelled")

    [ "evt_0000000000", draft.public_id, cancelled.public_id, "evt_\u0000", "x" * 10_000, nil, 42, [ @event.public_id ],
      { id: @event.public_id } ].each do |id|
      assert_equal :event_not_available, purchase(event_public_id: id).error, id.inspect.first(40)
    end
    assert_equal 0, Ticket.count
  end

  test "sold out when pending and confirmed tickets fill the event" do
    create_ticket(event: @event, status: "pending")
    create_ticket(event: @event, status: "confirmed")

    assert_no_difference -> { Ticket.count } do
      assert_equal :sold_out, purchase.error
    end
  end

  test "declined, cancelled and refunded tickets free the seat" do
    create_ticket(event: @event, status: "confirmed")
    %w[declined cancelled refunded].each { |status| create_ticket(event: @event, status:) }

    assert purchase.success?
    assert_equal :sold_out, purchase.error
  end

  test "errors are checked in order: request, event, seats" do
    @event.update_columns(capacity: 1)
    create_ticket(event: @event, status: "confirmed")
    draft = create_event(status: "draft")

    assert_equal :invalid_request, purchase(event_public_id: draft.public_id, card_number: "1").error
    assert_equal :event_not_available, purchase(event_public_id: draft.public_id).error
    assert_equal :sold_out, purchase.error
  end

  test "event cancelled after it was loaded is not available (state re-read under the lock)" do
    stale = Event.find(@event.id)
    Event.where(id: @event.id).update_all(status: "cancelled", cancelled_at: Time.current)

    with_stubbed(Event, :fetch_by_public_id!, ->(_id) { stale }) do
      assert_equal :event_not_available, purchase.error
    end
  end

  test "capacity reduced after the event was loaded is re-read under the lock" do
    stale = Event.find(@event.id)
    create_ticket(event: @event, status: "confirmed")
    Event.where(id: @event.id).update_all(capacity: 1)

    with_stubbed(Event, :fetch_by_public_id!, ->(_id) { stale }) do
      assert_equal :sold_out, purchase.error
    end
  end

  test "falha ao enfileirar o job do gateway desfaz a compra (nenhum ingresso criado)" do
    failing = Object.new
    def failing.perform_later(*) = raise(ActiveJob::EnqueueError, "queue unavailable")

    with_stubbed(GatewayResponseJob, :set, ->(**) { failing }) do
      assert_no_difference -> { Ticket.count } do
        assert_raises(ActiveJob::EnqueueError) { purchase }
      end
    end
    assert_equal 0, @event.seats_occupied
    assert purchase.success?
  end

  test "logs the new ticket without the card number" do
    output = StringIO.new
    previous = Rails.logger
    begin
      Rails.logger = ActiveSupport::Logger.new(output)
      ticket = purchase.ticket
    ensure
      Rails.logger = previous
    end

    assert_match "[ticket] #{ticket.public_id} none -> pending", output.string
    assert_no_match CARD, output.string
  end
end
