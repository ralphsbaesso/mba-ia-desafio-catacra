require "test_helper"

# Inspects the route table only (verb, path with parameter names and
# controller#action), without loading controllers: the parallel wave (F05, F06,
# F07) creates them later. Recognition is proven by each feature's integration tests.
class RoutesTest < ActiveSupport::TestCase
  EXPECTED = [
    [ "POST", "/events/:event_public_id/purchases(.:format)", "purchases#create" ],
    [ "GET", "/tickets(.:format)", "tickets#index" ],
    [ "POST", "/organizer/events/:event_public_id/publication(.:format)", "organizer/publications#create" ],
    [ "POST", "/organizer/events/:event_public_id/check_ins(.:format)", "organizer/check_ins#create" ],
    [ "POST", "/organizer/events/:event_public_id/cancellation(.:format)", "organizer/cancellations#create" ],
    [ "GET", "/api/partner/events(.:format)", "api/partner/events#index" ],
    [ "POST", "/api/partner/events/:event_id/purchases(.:format)", "api/partner/purchases#create" ],
    [ "GET", "/api/partner/tickets/:ticket_id(.:format)", "api/partner/tickets#show" ],
    [ "GET", "/events/:public_id(.:format)", "events#show" ],
    [ "PATCH", "/organizer/events/:public_id(.:format)", "organizer/events#update" ]
  ].freeze

  def route_table
    Rails.application.routes.routes.map do |route|
      [ route.verb, route.path.spec.to_s, "#{route.defaults[:controller]}##{route.defaults[:action]}" ]
    end
  end

  EXPECTED.each do |verb, path, endpoint|
    test "#{verb} #{path} goes to #{endpoint}" do
      assert_includes route_table, [ verb, path, endpoint ]
    end
  end

  test "no other route for the wave controllers" do
    wave = route_table.select { |_verb, _path, endpoint| endpoint.match?(%r{\A(api/partner/|organizer/(check_ins|cancellations)#)}) }

    assert_equal 5, wave.size, wave.inspect
  end
end

class MissingControllerResponseTest < ActionDispatch::IntegrationTest
  # All wave controllers exist now, so the mapping is checked on a route drawn
  # for the test only.
  test "a declared route without a controller answers a clean 404" do
    with_routing do |routes|
      routes.draw { get "/not_yet_created", to: "not_yet_created#show" }

      with_production_error_pages { get "/not_yet_created" }

      assert_response :not_found
      assert_no_match(/MissingController|uninitialized constant/, response.body)
    end
  end
end
