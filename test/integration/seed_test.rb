require "test_helper"

class SeedTest < ActiveSupport::TestCase
  SEED_ACCOUNTS = {
    "organizador.a@catraca.test" => [ "Organizador A", "organizer" ],
    "organizador.b@catraca.test" => [ "Organizador B", "organizer" ],
    "participante@catraca.test" => [ "Participante Seed", "participant" ]
  }.freeze

  def load_seed
    capture_io { Rails.application.load_seed }
  end

  def seed_users
    User.where("email_address LIKE ?", "%@catraca.test")
  end

  test "seed is idempotent and creates the documented accounts" do
    load_seed
    load_seed

    assert_equal 3, seed_users.count
    SEED_ACCOUNTS.each do |email, (name, role)|
      user = User.find_by!(email_address: email)
      assert_equal name, user.name
      assert_equal role, user.role
      assert User.authenticate_by(email_address: email, password: "catraca123")
    end
  end

  test "seed restores the documented password and role" do
    load_seed
    User.find_by!(email_address: "organizador.a@catraca.test").update!(password: "outra-senha", role: "participant")

    load_seed

    user = User.authenticate_by(email_address: "organizador.a@catraca.test", password: "catraca123")
    assert user&.organizer?
  end
end
