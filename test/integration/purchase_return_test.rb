require "test_helper"

class PurchaseReturnTest < ActionDispatch::IntegrationTest
  setup do
    @event = create_event(name: "Show do Retorno", capacity: 2)
  end

  test "visitor sees login and sign-up links instead of the card form" do
    get event_path(@event)

    assert_select "input[name='purchase[card_number]']", count: 0
    assert_select ".purchase-login", /Entre ou crie uma conta para comprar/
    assert_select ".purchase-login a[href=?]", new_session_path(return_to: event_path(@event)), "Entrar"
    assert_select ".purchase-login a[href=?]", new_registration_path(return_to: event_path(@event)), "Criar conta"
  end

  test "visitor -> event -> login -> back to the event" do
    participant = create_participant

    get event_path(@event)
    get new_session_path(return_to: event_path(@event))
    post session_path, params: { email_address: participant.email_address, password: "segredo123" }

    assert_redirected_to event_path(@event)
    follow_redirect!
    assert_select "input[name='purchase[card_number]']"
  end

  test "visitor -> event -> sign-up -> back to the event" do
    get event_path(@event)
    get new_registration_path(return_to: event_path(@event))
    post registration_path, params: { user: { name: "Nova", email_address: "nova@example.com", password: "segredo123" } }

    assert_redirected_to event_path(@event)
    follow_redirect!
    assert_select "input[name='purchase[card_number]']"
  end

  test "visitor purchase attempt goes to login and comes back to the event" do
    participant = create_participant

    post event_purchases_path(@event), params: { purchase: { card_number: "4000000000000001" } }
    assert_redirected_to new_session_path(return_to: event_path(@event))
    follow_redirect!

    post session_path, params: { email_address: participant.email_address, password: "segredo123" }
    assert_redirected_to event_path(@event)
    assert_equal 0, Ticket.count
  end

  test "a protected page sends its path (not a Host-based URL) and comes back after login" do
    participant = create_participant

    get "/tickets?ordem=1", headers: { "HOST" => "evil.example" }
    assert_equal "/session/new?return_to=%2Ftickets%3Fordem%3D1", URI(response.location).request_uri
    follow_redirect!
    assert_equal "/tickets?ordem=1", session[:return_to_after_authenticating]

    post session_path, params: { email_address: participant.email_address, password: "segredo123" }
    assert_equal "/tickets?ordem=1", URI(response.location).request_uri
  end

  test "opening login or sign-up without return_to clears the stored return" do
    get new_session_path(return_to: event_path(@event))
    assert_equal event_path(@event), session[:return_to_after_authenticating]

    get new_session_path
    assert_nil session[:return_to_after_authenticating]

    get new_registration_path(return_to: event_path(@event))
    get new_registration_path
    assert_nil session[:return_to_after_authenticating]
  end

  test "a failed login keeps the return and the links between login and sign-up pass it on" do
    participant = create_participant
    get new_session_path(return_to: event_path(@event))
    assert_select "a[href=?]", new_registration_path(return_to: event_path(@event)), "Criar conta"

    post session_path, params: { email_address: participant.email_address, password: "errada123" }
    assert_redirected_to new_session_path(return_to: event_path(@event))
    follow_redirect!

    post session_path, params: { email_address: participant.email_address, password: "segredo123" }
    assert_redirected_to event_path(@event)

    sign_out
    get new_registration_path(return_to: event_path(@event))
    assert_select "a[href=?]", new_session_path(return_to: event_path(@event)), "Entrar"
  end

  test "sign-up without return_to goes to the storefront" do
    post registration_path, params: { user: { name: "Nova", email_address: "nova@example.com", password: "segredo123" } }

    assert_redirected_to root_path
  end

  test "external or malformed return_to values are ignored" do
    [ "https://evil.example/x", "//evil.example", "/\\evil.example", "javascript:alert(1)", "evil", "/a b",
      "/a\u0000b", "/#{"a" * 3_000}", [ "/events" ] ].each do |value|
      get new_registration_path, params: { return_to: value }
      post registration_path, params: { user: { name: "N", email_address: "n#{SecureRandom.hex(4)}@example.com", password: "segredo123" } }

      assert_redirected_to root_path, value.inspect.first(40)
      sign_out
    end
  end
end
