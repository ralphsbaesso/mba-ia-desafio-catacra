# Partner API boundary (F05).
#
# No route consumes JSON through params: the partner API reads the raw body
# itself, after authenticating. Without the JSON parser, Rails never parses the
# body before the API key check (a malformed body would otherwise become a 400).
# This holds for the whole app: a future route that needs JSON reads
# request.raw_post.
ActionDispatch::Request.parameter_parsers = ActionDispatch::Request.parameter_parsers.except(:json)

# Rack middleware for the paths the router sends to /api/partner (repeated
# slashes included, as the router squeezes them). Other paths pass through
# untouched.
#
# - Marks the body and the query string as already parsed (empty) and drops the
#   method override header, so neither Rack (Rack::MethodOverride) nor Rails
#   parses them: no 400/500 for a malformed form, multipart body or query
#   string, no _method override, and a card number sent as a form key never
#   reaches the request log.
# - Scrubs a path with invalid UTF-8 (the router would answer 400 before the
#   API key check); the id then simply matches nothing.
# - Turns an error response that is not JSON into {"error":"<code>"}: the 404
#   of the router for an unknown route, or a 4xx/5xx produced outside the
#   controller. Exceptions inside the controller are handled by its
#   around_action; the rescue here is only a safety net.
class PartnerApiBoundary
  PATH_PREFIX = "/api/partner".b.freeze

  # Logs the class and the first application frame of an unexpected error and
  # reports it to Rails.error without its message (which could carry request
  # data) under source "partner-api".
  def self.report_unexpected(error)
    Rails.logger.error("[partner-api] unexpected #{error.class} at #{Rails.backtrace_cleaner.clean(error.backtrace || []).first}")
    report = UnexpectedError.new("#{error.class} in the partner API")
    report.set_backtrace(error.backtrace || [])
    Rails.error.report(report, handled: true, source: "partner-api", context: { error_class: error.class.name })
  end

  # What Rails.error receives instead of the original exception.
  class UnexpectedError < StandardError; end

  def initialize(app)
    @app = app
  end

  def call(env)
    return @app.call(env) unless partner_api?(env["PATH_INFO"])

    call_partner_api(env)
  end

  private
    def call_partner_api(env)
      mark_parameters_as_parsed(env)
      scrub_path(env)
      status, headers, body = @app.call(env)
      return [ status, headers, body ] if status.to_i < 400 || json?(headers)

      body.close if body.respond_to?(:close)
      error_response(status.to_i)
    rescue StandardError => e
      self.class.report_unexpected(e)
      error_response(500)
    end

    def mark_parameters_as_parsed(env)
      env.delete("HTTP_X_HTTP_METHOD_OVERRIDE")
      env[Rack::RACK_REQUEST_FORM_INPUT] = env[Rack::RACK_INPUT]
      env[Rack::RACK_REQUEST_FORM_HASH] = {}
      env["action_dispatch.request.request_parameters"] = {}
      env["action_dispatch.request.query_parameters"] = {}
    end

    def scrub_path(env)
      decoded = Rack::Utils.unescape_path(env["PATH_INFO"].to_s.b).dup.force_encoding(Encoding::UTF_8)
      env["PATH_INFO"] = Rack::Utils.escape_path(decoded.scrub) unless decoded.valid_encoding?
    end

    # Decided on the raw bytes, so an invalid encoding cannot raise here; any
    # other failure leaves the request to the regular Rails stack.
    def partner_api?(path)
      path = path.to_s.b.squeeze("/")
      path == PATH_PREFIX || path.start_with?("#{PATH_PREFIX}/", "#{PATH_PREFIX}.")
    rescue StandardError
      false
    end

    def json?(headers)
      headers.any? { |name, value| name.to_s.casecmp?("content-type") && value.to_s.include?("application/json") }
    end

    def error_response(status)
      code = if status == 404 then "not_found"
      elsif status >= 500 then "internal_error"
      else "invalid_request"
      end
      [ status, { "content-type" => "application/json; charset=utf-8" }, [ { error: code }.to_json ] ]
    end
end

Rails.application.config.middleware.insert_before Rack::MethodOverride, PartnerApiBoundary
