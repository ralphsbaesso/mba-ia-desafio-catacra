require "test_helper"

class UserTest < ActiveSupport::TestCase
  def build_user(**attrs)
    User.new({ name: "Ana", email_address: "ana@example.com", password: "segredo123" }.merge(attrs))
  end

  test "valid with name, email and password" do
    assert build_user.valid?
  end

  test "role defaults to participant" do
    user = build_user
    user.save!

    assert_equal "participant", user.reload.role
    assert user.participant?
    assert_not user.organizer?
  end

  test "role only accepts participant or organizer" do
    user = build_user(role: "admin")

    assert_not user.valid?
    assert user.errors.of_kind?(:role, :inclusion)
  end

  test "database rejects an unknown role" do
    user = build_user
    user.save!

    assert_raises(ActiveRecord::StatementInvalid) do
      user.update_column(:role, "admin")
    end
  end

  test "name is required" do
    user = build_user(name: "")

    assert_not user.valid?
    assert user.errors.of_kind?(:name, :blank)
  end

  test "email is required" do
    user = build_user(email_address: "")

    assert_not user.valid?
    assert user.errors.of_kind?(:email_address, :blank)
  end

  test "malformed email is rejected" do
    user = build_user(email_address: "sem-arroba")

    assert_not user.valid?
    assert user.errors.of_kind?(:email_address, :invalid)
  end

  test "email is normalized to stripped lowercase" do
    user = build_user(email_address: "  Ana@Example.COM ")

    assert_equal "ana@example.com", user.email_address
  end

  test "email with another case is a duplicate" do
    build_user.save!
    duplicate = build_user(email_address: "ANA@example.com")

    assert_not duplicate.valid?
    assert duplicate.errors.of_kind?(:email_address, :taken)
  end

  test "database enforces unique email" do
    build_user.save!
    duplicate = build_user

    assert_raises(ActiveRecord::RecordNotUnique) { duplicate.save!(validate: false) }
  end

  test "password must have at least 8 characters" do
    user = build_user(password: "1234567")

    assert_not user.valid?
    assert user.errors.of_kind?(:password, :too_short)
  end

  test "password is required" do
    user = build_user(password: "")

    assert_not user.valid?
    assert user.errors.of_kind?(:password, :blank)
  end

  test "authenticate_by finds the user by normalized email" do
    build_user.save!

    assert User.authenticate_by(email_address: " ANA@example.com", password: "segredo123")
    assert_nil User.authenticate_by(email_address: "ana@example.com", password: "errada123")
  end
end
