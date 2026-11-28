require "test_helper"

class Organizer::CheckInsTest < ActionDispatch::IntegrationTest
  setup do
    @organizer = users(:organizer)
    @event = create_event(organizer: @organizer)
    @ticket = create_ticket(event: @event, code: "ABCD2345")
  end

  test "management page of a published event shows the check-in form and an empty result" do
    sign_in_as @organizer

    get organizer_event_path(@event)

    assert_select "form[action=?][method=post]", organizer_event_check_ins_path(@event) do
      assert_select "input[type=text][name=?]", "check_in[code]"
      assert_select "input[type=submit][value=?]", "Fazer check-in"
    end
    assert_select "#check-in-result", text: ""
  end

  test "result is an always-present status region described by the code field" do
    sign_in_as @organizer

    get organizer_event_path(@event)
    assert_select "#check-in-result[role=status]", text: ""
    assert_select "input[name=?][aria-describedby=check-in-result][maxlength=?]", "check_in[code]",
                  Tickets::CheckIn::MAX_INPUT_LENGTH.to_s

    post_check_in(@event, "ABCD2345")
    follow_redirect!
    assert_select "#check-in-result[role=status]", text: "Entrada liberada"
    assert_select "input[name=?][aria-describedby=check-in-result][autofocus]", "check_in[code]"
  end

  test "draft event does not show the check-in form" do
    draft = create_event(organizer: @organizer, status: "draft")
    sign_in_as @organizer

    get organizer_event_path(draft)

    assert_select "input[name=?]", "check_in[code]", count: 0
    assert_select "#check-in-result", count: 0
  end

  test "owner checks in: redirect to the management page with the message inside #check-in-result" do
    sign_in_as @organizer

    post_check_in(@event, " abcd2345 ")

    assert_redirected_to organizer_event_path(@event)
    assert_response :see_other
    follow_redirect!
    assert_select "#check-in-result", text: "Entrada liberada"
    assert_not_nil @ticket.reload.checked_in_at
    assert_equal "confirmed", @ticket.status
  end

  test "each R10 message shows inside #check-in-result" do
    pending = create_ticket(event: @event, status: "pending")
    other_event_ticket = create_ticket(event: create_event, code: "OTHR2345")
    sign_in_as @organizer

    [ [ "ZZZZZZZZ", "Ingresso inválido para este evento" ],
      [ other_event_ticket.code, "Ingresso inválido para este evento" ],
      [ pending.code, "Ingresso não confirmado" ],
      [ "ABCD2345", "Entrada liberada" ],
      [ "ABCD2345", "Ingresso já utilizado" ] ].each do |code, message|
      post_check_in(@event, code)
      follow_redirect!
      assert_select "#check-in-result", { text: message }, "code #{code}"
    end
    assert_nil other_event_ticket.reload.checked_in_at
  end

  test "reloading the page after a check-in shows no result and checks in nothing" do
    sign_in_as @organizer
    post_check_in(@event, "ABCD2345")
    follow_redirect!
    checked_in_at = @ticket.reload.checked_in_at

    get organizer_event_path(@event)

    assert_select "#check-in-result", text: ""
    assert_equal checked_in_at, @ticket.reload.checked_in_at
  end

  test "cancelled event keeps the form and applies the R10 order" do
    @event.update_columns(status: "cancelled", cancelled_at: Time.current)
    sign_in_as @organizer

    get organizer_event_path(@event)
    assert_select "input[name=?]", "check_in[code]"
    assert_no_match "Evento cancelado", response.body

    post_check_in(@event, "ABCD2345")
    follow_redirect!
    assert_select "#check-in-result", text: "Evento cancelado"
    assert_nil @ticket.reload.checked_in_at

    post_check_in(@event, "ZZZZZZZZ")
    follow_redirect!
    assert_select "#check-in-result", text: "Ingresso inválido para este evento"
  end

  test "hostile check_in params are an invalid code, never an error" do
    sign_in_as @organizer

    [ { check_in: { code: [ "ABCD2345" ] } }, { check_in: { code: { x: "ABCD2345" } } }, { check_in: "ABCD2345" },
      {}, { check_in: { code: "ABCD\u00002345" } }, { check_in: { code: "A" * 100_000 } } ].each do |params|
      post organizer_event_check_ins_path(@event), params: params
      assert_response :see_other, params.inspect.first(60)
      follow_redirect!
      assert_select "#check-in-result", text: "Ingresso inválido para este evento"
    end
    assert_nil @ticket.reload.checked_in_at
  end

  test "another organizer gets 404 and checks in nothing" do
    other = create_organizer
    sign_in_as other

    with_production_error_pages { post_check_in(@event, "ABCD2345") }

    assert_response :not_found
    assert_no_match @event.name, response.body
    assert_nil @ticket.reload.checked_in_at
  end

  test "malformed event id is a 404" do
    sign_in_as @organizer

    with_production_error_pages { post "/organizer/events/evt_%00/check_ins", params: { check_in: { code: "ABCD2345" } } }

    assert_response :not_found
  end

  test "participant gets 404 and checks in nothing" do
    sign_in_as users(:participant)

    post_check_in(@event, "ABCD2345")

    assert_response :not_found
    assert_nil @ticket.reload.checked_in_at
  end

  test "visitor is sent to the login page and checks in nothing" do
    post_check_in(@event, "ABCD2345")

    assert_response :redirect
    assert_match %r{/session/new}, response.location
    assert_nil @ticket.reload.checked_in_at
  end
end
