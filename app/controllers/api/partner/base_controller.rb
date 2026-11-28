module Api
  module Partner
    # Base of the partner API: no session, no cookies, no CSRF, no browser check
    # (does not inherit from ApplicationController). The API key is checked
    # before anything else, the body is never read through params and every
    # response, including errors, is JSON.
    class BaseController < ActionController::API
      wrap_parameters false

      # Declared first, so it wraps the key check and the action.
      around_action :render_internal_error_on_failure
      before_action :authenticate_partner!

      private
        def authenticate_partner!
          key = request.headers["X-Api-Key"]
          expected = ENV.fetch("PARTNER_API_KEY", "")
          return if key.is_a?(String) && expected.present? && ActiveSupport::SecurityUtils.secure_compare(key, expected)

          render_error(:unauthorized, "unauthorized")
        end

        # Route ids come from the path, never from params. A value with invalid
        # encoding is treated as missing.
        def path_param(name)
          value = request.path_parameters[name]
          value if value.is_a?(String) && value.valid_encoding?
        end

        def render_error(status, code)
          render json: { error: code }, status:
        end

        # The single handler of unexpected errors of the API. Not rescue_from,
        # which logs the exception message: it could carry request data. Only
        # the class and the first application frame are logged; the exception
        # goes to the Rails error reporter.
        def render_internal_error_on_failure
          yield
        rescue StandardError => e
          Rails.logger.error("[partner-api] unexpected #{e.class} at #{Rails.backtrace_cleaner.clean(e.backtrace || []).first}")
          Rails.error.report(e, handled: true, source: "partner-api")
          render_error(:internal_server_error, "internal_error")
        end
    end
  end
end
