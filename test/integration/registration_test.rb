require "test_helper"

class RegistrationTest < ActionDispatch::IntegrationTest
  def register(**attrs)
    post registration_path, params: {
      user: { name: "Ana Teste", email_address: "ana@example.com", password: "segredo123" }.merge(attrs)
    }
  end

  test "sign-up form has only name, email and password" do
    get new_registration_path

    assert_response :success
    assert_select "input[name='user[name]']"
    assert_select "input[name='user[email_address]']"
    assert_select "input[name='user[password]']"
    assert_select "[name='user[role]']", count: 0
  end

  test "sign-up creates a participant and logs them in" do
    assert_difference -> { User.count }, 1 do
      register
    end

    assert_redirected_to root_path
    user = User.find_by!(email_address: "ana@example.com")
    assert user.participant?
    assert cookies[:session_id].present?

    follow_redirect!
    assert_select "nav", text: /Ana Teste/
    assert_select "nav button", "Sair"
  end

  test "role sent in params is ignored" do
    register(role: "organizer")

    assert_equal "participant", User.find_by!(email_address: "ana@example.com").role
  end

  test "email is normalized on sign-up" do
    register(email_address: "  ANA@Example.com ")

    assert User.exists?(email_address: "ana@example.com")
  end

  {
    "duplicate email" => [ { email_address: "PAULA@example.com" }, :email_address ],
    "malformed email" => [ { email_address: "sem-arroba" }, :email_address ],
    "blank name" => [ { name: "" }, :name ],
    "blank password" => [ { password: "" }, :password ],
    "short password" => [ { password: "1234567" }, :password ]
  }.each do |description, (attrs, field)|
    test "rejects #{description} with a field message" do
      assert_no_difference -> { User.count } do
        register(**attrs)
      end

      assert_response :unprocessable_entity
      assert_select "#user_#{field}_error", minimum: 1
      assert_nil cookies[:session_id]
    end
  end

  test "rejects an email with a null byte as invalid" do
    assert_no_difference -> { User.count } do
      register(email_address: "a\0b@x.com")
    end

    assert_response :unprocessable_entity
    # Nokogiri stops parsing at the echoed null byte, so match the raw body.
    assert_includes response.body, 'id="user_email_address_error">E-mail não é válido<'
  end

  test "rejects a name with a null byte" do
    assert_no_difference -> { User.count } do
      register(name: "Ana\0")
    end

    assert_response :unprocessable_entity
    assert_includes response.body, 'id="user_name_error">Nome não é válido<'
  end

  test "rejects an email used by a seed account" do
    load_seed
    register(email_address: "organizador.a@catraca.test")

    assert_response :unprocessable_entity
    assert_select "#user_email_address_error", /já está em uso/
  end

  test "unique index violation from a concurrent sign-up becomes a field error" do
    User.define_method(:save) { |*| raise ActiveRecord::RecordNotUnique, "duplicate key" }
    begin
      assert_no_difference -> { User.count } do
        register
      end
    ensure
      User.remove_method(:save)
    end

    assert_response :unprocessable_entity
    assert_select "#user_email_address_error", /já está em uso/
    assert_nil cookies[:session_id]
  end

  test "short password message agrees in gender" do
    register(password: "1234567")

    assert_select "#user_password_error", "Senha é muito curta (mínimo: 8 caracteres)"
  end

  test "logged-in user is redirected away from the sign-up page" do
    sign_in_as users(:participant)

    get new_registration_path

    assert_redirected_to root_path
  end

  private
    def load_seed
      capture_io { Rails.application.load_seed }
    end
end
