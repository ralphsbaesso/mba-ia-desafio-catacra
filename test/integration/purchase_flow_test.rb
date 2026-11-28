require "test_helper"

class PurchaseFlowTest < ActionDispatch::IntegrationTest
  CARD = "4000000000000001".freeze

  setup do
    @event = create_event(name: "Show da Compra", capacity: 2, price_cents: 10_000)
    @participant = create_participant
  end

  def buy(event = @event, card_number: CARD)
    post event_purchases_path(event), params: { purchase: { card_number: } }
  end

  test "event page offers the purchase form with the available seats" do
    create_ticket(event: @event, status: "pending")
    sign_in_as @participant

    get event_path(@event)

    assert_select "#card-number-hint", "Pagamento simulado: use um número de teste de 16 dígitos"

    assert_select ".purchase .seats-available", /Vagas disponíveis: 1/
    assert_select "form[action=?][method=post]", event_purchases_path(@event) do
      assert_select "input[name='purchase[card_number]']"
    end
  end

  test "participant buys and lands on Meus ingressos with a pending ticket" do
    sign_in_as @participant

    assert_difference -> { @event.tickets.count }, 1 do
      buy
    end

    assert_redirected_to tickets_path
    ticket = @event.tickets.last
    assert_equal [ @participant, @participant.email_address, "storefront", "0001", 10_000 ],
                 [ ticket.user, ticket.buyer_email, ticket.channel, ticket.card_last4, ticket.price_cents ]
    assert_enqueued_with(job: GatewayResponseJob, args: [ ticket.id, true ])

    follow_redirect!
    assert_select ".flash-notice"
    assert_select "##{ticket.public_id} .ticket-event", "Show da Compra"
    assert_select "##{ticket.public_id} .ticket-status", "pendente"
    assert_select "##{ticket.public_id} .ticket-code", ticket.code

    perform_enqueued_jobs
    get tickets_path
    assert_select "##{ticket.public_id} .ticket-status", "confirmado"
  end

  test "visitor is sent to the login page and nothing is bought" do
    assert_no_difference -> { Ticket.count } do
      buy
    end

    assert_redirected_to new_session_path(return_to: event_path(@event))
  end

  test "organizer sees a notice instead of the purchase form" do
    sign_in_as users(:organizer)

    get event_path(@event)

    assert_select ".purchase .purchase-organizer", "Somente participantes podem comprar ingressos"
    assert_select "input[name='purchase[card_number]']", count: 0
  end

  test "organizer is redirected with an alert and nothing is bought" do
    sign_in_as users(:organizer)

    assert_no_difference -> { Ticket.count } do
      buy
    end

    assert_redirected_to event_path(@event)
    follow_redirect!
    assert_select ".flash-alert", "Somente participantes podem comprar ingressos"
  end

  test "invalid card shows the message and creates nothing" do
    sign_in_as @participant

    [ "123", "abcdabcdabcdabcd", "4000000000000001\u0000" ].each do |card|
      assert_no_difference -> { Ticket.count } do
        buy(card_number: card)
      end
      assert_redirected_to event_path(@event)
    end
    follow_redirect!
    assert_select ".flash-alert", "Número de cartão inválido"
  end

  test "hostile card parameters are validation errors, never 500" do
    sign_in_as @participant

    [ { purchase: { card_number: [ CARD ] } }, { purchase: { card_number: { a: CARD } } }, { purchase: CARD }, {},
      { purchase: { card_number: "" } } ].each do |params|
      assert_no_difference -> { Ticket.count } do
        post event_purchases_path(@event), params:
      end
      assert_redirected_to event_path(@event), params.inspect
    end
  end

  test "sold out: Ingressos esgotados on the event page, on the storefront and as the answer" do
    create_ticket(event: @event, status: "pending")
    create_ticket(event: @event, status: "confirmed")
    sign_in_as @participant

    get event_path(@event)
    assert_select ".purchase .sold-out", "Ingressos esgotados"
    assert_select "input[name='purchase[card_number]']", count: 0

    get root_path
    assert_select "##{@event.public_id} .sold-out", "Ingressos esgotados"

    assert_no_difference -> { Ticket.count } do
      buy
    end
    assert_redirected_to event_path(@event)
    follow_redirect!
    assert_select ".flash-alert", "Ingressos esgotados"
  end

  test "storefront shows the available seats of each event" do
    create_ticket(event: @event, status: "pending")

    get root_path

    assert_select "##{@event.public_id} .event-seats", "Vagas disponíveis: 1"
  end

  test "a declined ticket frees the seat again" do
    create_ticket(event: @event, status: "confirmed")
    pending = create_ticket(event: @event, status: "pending")
    get event_path(@event)
    assert_select ".sold-out", "Ingressos esgotados"

    GatewayResponseJob.perform_now(pending.id, false)

    sign_in_as @participant
    get event_path(@event)
    assert_select "input[name='purchase[card_number]']"
  end

  test "draft, cancelled or missing events answer 404 and create nothing" do
    sign_in_as @participant
    draft = create_event(status: "draft")
    cancelled = create_event(status: "cancelled")

    with_production_error_pages do
      get event_path(draft)
      assert_response :not_found

      [ draft.public_id, cancelled.public_id, "evt_0000000000", "evt_%00" ].each do |id|
        assert_no_difference -> { Ticket.count } do
          post "/events/#{id}/purchases", params: { purchase: { card_number: CARD } }
        end
        assert_response :not_found
      end
    end
  end

  test "published draft shows the form" do
    draft = create_event(status: "draft", capacity: 3)
    draft.publish!
    sign_in_as @participant

    get event_path(draft)

    assert_select ".seats-available", /3/
    assert_select "input[name='purchase[card_number]']"
  end

  test "card number is filtered from the logs" do
    assert_equal "[FILTERED]", Rails.application.config.filter_parameters.then { |filters|
      ActiveSupport::ParameterFilter.new(filters).filter("purchase" => { "card_number" => CARD })["purchase"]["card_number"]
    }
  end
end
