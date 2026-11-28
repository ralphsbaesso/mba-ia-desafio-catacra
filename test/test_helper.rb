# Safety lock: tests must never touch the application database.
unless ENV.fetch("DATABASE_URL", "").end_with?("_test")
  abort "Abortado: a DATABASE_URL precisa apontar para um banco terminado em _test. " \
        "Rode os testes com ./bin/test ou ./bin/gates."
end

ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require_relative "test_helpers/session_test_helper"
require_relative "test_helpers/rendering_test_helper"
# Shared builders (F04) and per-feature helpers (test/support/<feature>_helpers.rb);
# each file includes its module where it is needed.
Dir[File.join(__dir__, "support", "**", "*.rb")].sort.each { |file| require file }

module ActiveSupport
  class TestCase
    # Single process: the test database is prepared once by db:create db:migrate.
    parallelize(workers: 1)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all
  end
end
