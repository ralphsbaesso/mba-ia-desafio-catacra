require "test_helper"

class SessionTest < ActionDispatch::IntegrationTest
  def log_in(email, password = "password123")
    post session_path, params: { email_address: email, password: password }
  end

  test "login page renders" do
    get new_session_path

    assert_response :success
    assert_select "input[name=email_address]"
    assert_select "input[name=password]"
  end

  test "participant logs in and goes home" do
    log_in "paula@example.com"

    assert_redirected_to root_path
    follow_redirect!
    assert_select "nav", text: /Paula Participante/
    assert_select "nav button", "Sair"
  end

  test "login treats email case and spaces as the same email" do
    log_in "  PAULA@Example.com "

    assert_redirected_to root_path
    assert cookies[:session_id].present?
  end

  test "organizer logs in and goes to the organizer area" do
    log_in "otavio@example.com"

    assert_redirected_to organizer_root_path
  end

  test "participant returns to the page they tried to open" do
    get organizer_root_path
    assert_redirected_to new_session_path

    log_in "paula@example.com"

    assert_redirected_to "http://www.example.com/organizer"
  end

  test "wrong password shows a single error message" do
    log_in "paula@example.com", "errada"

    assert_redirected_to new_session_path
    assert_nil cookies[:session_id]
    follow_redirect!
    assert_select ".flash-alert", "E-mail ou senha inválidos"
    assert_select "nav a", "Entrar"
  end

  test "unknown email shows the same error message" do
    log_in "naoexiste@example.com"

    assert_redirected_to new_session_path
    follow_redirect!
    assert_select ".flash-alert", "E-mail ou senha inválidos"
  end

  test "logout destroys the session" do
    log_in "paula@example.com"

    assert_difference -> { Session.count }, -1 do
      delete session_path
    end

    assert_redirected_to root_path
    follow_redirect!
    assert_select "nav a", "Entrar"
    assert_select "nav", text: /Paula Participante/, count: 0
  end

  test "a session deleted from the database counts as a visitor" do
    log_in "paula@example.com"
    Session.delete_all

    get root_path

    assert_select "nav a", "Entrar"
    get organizer_root_path
    assert_redirected_to new_session_path
  end

  test "logged-in user is redirected away from the login page" do
    log_in "paula@example.com"

    get new_session_path

    assert_redirected_to root_path
  end

  test "twelve logins in a row are not throttled" do
    12.times do
      log_in "paula@example.com"
      assert_redirected_to root_path
      delete session_path
    end
  end

  test "navigation for a visitor" do
    get root_path

    assert_select "nav a[href=?]", new_session_path, text: "Entrar"
    assert_select "nav a[href=?]", new_registration_path, text: "Criar conta"
    assert_select "nav a", text: "Área do organizador", count: 0
  end

  test "navigation for a participant" do
    sign_in_as users(:participant)
    get root_path

    assert_select "nav", text: /Paula Participante/
    assert_select "nav button", "Sair"
    assert_select "nav a", text: "Entrar", count: 0
    assert_select "nav a", text: "Área do organizador", count: 0
  end

  test "navigation for an organizer" do
    sign_in_as users(:organizer)
    get root_path

    assert_select "nav", text: /Otávio Organizador/
    assert_select "nav button", "Sair"
    assert_select "nav a[href=?]", organizer_root_path, text: "Área do organizador"
  end
end
