require "test_helper"

class MyTicketsTest < ActionDispatch::IntegrationTest
  setup do
    @participant = create_participant
    @event = create_event(name: "Show Meu")
  end

  test "lists event, status label and code, newest first, only of the owner" do
    older = create_ticket(event: @event, user: @participant, status: "declined", created_at: 2.days.ago)
    newer = create_ticket(event: create_event(name: "Show Novo"), user: @participant, status: "confirmed")
    foreign = create_ticket(event: @event, user: create_participant, status: "confirmed")
    partner = create_ticket(event: @event, channel: "partner", buyer_email: @participant.email_address)
    sign_in_as @participant

    get tickets_path

    assert_response :success
    assert_select "h1", "Meus ingressos"
    assert_select "tr.ticket", 2
    assert_select "tr.ticket:first-child##{newer.public_id} .ticket-event", "Show Novo"
    assert_select "##{older.public_id} .ticket-status", "recusado"
    assert_select "##{older.public_id} .ticket-code", older.code
    assert_no_match foreign.code, response.body
    assert_no_match partner.code, response.body
  end

  test "empty list" do
    sign_in_as @participant

    get tickets_path

    assert_select "p", "Você ainda não comprou ingressos."
  end

  test "layout links to Meus ingressos for participants only" do
    sign_in_as @participant
    get root_path
    assert_select "nav a[href=?]", tickets_path, "Meus ingressos"

    sign_in_as users(:organizer)
    get root_path
    assert_select "nav a[href=?]", tickets_path, count: 0
  end

  test "visitor is sent to the login page" do
    get tickets_path

    assert_redirected_to new_session_path(return_to: tickets_path)
  end
end
