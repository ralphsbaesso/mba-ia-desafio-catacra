require "test_helper"

class OrganizerAccessTest < ActionDispatch::IntegrationTest
  test "visitor is redirected to the login page" do
    get organizer_root_path

    assert_redirected_to new_session_path(return_to: organizer_root_path)
  end

  test "participant gets 404 without organizer content" do
    sign_in_as users(:participant)

    get organizer_root_path

    assert_response :not_found
    assert_no_match "Área do organizador", response.body
  end

  test "participant gets 404 on any organizer subpath" do
    sign_in_as users(:participant)

    get "/organizer/events"

    assert_response :not_found
    assert_no_match "Área do organizador", response.body
  end

  test "organizer area redirects the organizer to the event list" do
    sign_in_as users(:organizer)

    get organizer_root_path

    assert_redirected_to organizer_events_path
    follow_redirect!
    assert_select "h1", "Meus eventos"
  end
end
