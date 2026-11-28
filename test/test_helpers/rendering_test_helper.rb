module RenderingTestHelper
  # Partial templates rendered while the block runs, e.g. "organizer/events/_dashboard".
  def rendered_partials
    partials = []
    callback = ->(event) { partials << event.payload[:identifier].sub(%r{\A.*app/views/}, "").sub(/\.html\.erb\z/, "") }
    ActiveSupport::Notifications.subscribed(callback, "render_partial.action_view") { yield }
    partials
  end

  # Renders error pages as in production (public/404.html). The test debug page
  # quotes test source, which would leak strings into "not shown" assertions.
  def with_production_error_pages
    env_config = Rails.application.env_config
    previous = env_config["action_dispatch.show_detailed_exceptions"]
    env_config["action_dispatch.show_detailed_exceptions"] = false
    yield
  ensure
    env_config["action_dispatch.show_detailed_exceptions"] = previous
  end
end

ActiveSupport.on_load(:action_dispatch_integration_test) do
  include RenderingTestHelper
end
