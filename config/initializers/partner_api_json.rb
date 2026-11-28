# Partner API boundary (F05).
#
# No route consumes JSON through params: the partner API reads request.raw_post
# itself, after authenticating. Without the JSON parser, Rails never parses the
# body before the API key check (a malformed body would otherwise become a 400).
ActionDispatch::Request.parameter_parsers = ActionDispatch::Request.parameter_parsers.except(:json)

# Rack middleware for every path under /api/partner:
#
# - Marks the body and the query string as already parsed (empty), so neither
#   Rack (Rack::MethodOverride) nor Rails parses them: no 400/500 for a
#   malformed form or multipart body or query string, and a card number sent as
#   a form key never reaches the request log.
# - Scrubs a path with invalid UTF-8 (the router would answer 400 before the
#   API key check); the id then simply matches nothing.
# - Turns any error response that is not JSON (unknown route, exception
#   rendered by ActionDispatch::ShowExceptions) into {"error":"<code>"}.
class PartnerApiBoundary
  PATH_PREFIX = "/api/partner".freeze
  ERROR_CODES = { 400 => "invalid_request", 401 => "unauthorized", 404 => "not_found", 422 => "invalid_request" }.freeze

  def initialize(app)
    @app = app
  end

  def call(env)
    return @app.call(env) unless partner_api?(env["PATH_INFO"].to_s)

    mark_parameters_as_parsed(env)
    scrub_path(env)
    status, headers, body = @app.call(env)
    return [ status, headers, body ] if status.to_i < 400 || json?(headers)

    body.close if body.respond_to?(:close)
    error_response(status.to_i)
  rescue StandardError => e
    Rails.logger.error("[partner-api] unexpected #{e.class}")
    error_response(500)
  end

  private
    def mark_parameters_as_parsed(env)
      env[Rack::RACK_REQUEST_FORM_INPUT] = env[Rack::RACK_INPUT]
      env[Rack::RACK_REQUEST_FORM_HASH] = {}
      env["action_dispatch.request.request_parameters"] = {}
      env["action_dispatch.request.query_parameters"] = {}
    end

    def scrub_path(env)
      decoded = Rack::Utils.unescape_path(env["PATH_INFO"]).dup.force_encoding(Encoding::UTF_8)
      env["PATH_INFO"] = Rack::Utils.escape_path(decoded.scrub) unless decoded.valid_encoding?
    end

    def partner_api?(path)
      path == PATH_PREFIX || path.start_with?("#{PATH_PREFIX}/", "#{PATH_PREFIX}.")
    end

    def json?(headers)
      headers.any? { |name, value| name.to_s.casecmp?("content-type") && value.to_s.include?("application/json") }
    end

    def error_response(status)
      code = ERROR_CODES.fetch(status) do
        status >= 500 ? "internal_error" : Rack::Utils::HTTP_STATUS_CODES.fetch(status, "error").parameterize(separator: "_")
      end
      [ status, { "content-type" => "application/json; charset=utf-8" }, [ { error: code }.to_json ] ]
    end
end

Rails.application.config.middleware.insert_before Rack::MethodOverride, PartnerApiBoundary
