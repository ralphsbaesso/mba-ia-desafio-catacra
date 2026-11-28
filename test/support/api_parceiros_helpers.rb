# Helpers for the partner API (F05) integration tests.
module ApiParceirosHelpers
  PARTNER_KEY = ENV.fetch("PARTNER_API_KEY", "catraca-partner-key-dev")
  VALID_CARD = "4000000000000001".freeze

  def partner_headers(key: PARTNER_KEY, content_type: "application/json")
    { "X-Api-Key" => key, "Content-Type" => content_type }.compact
  end

  def partner_get(path, key: PARTNER_KEY)
    get path, headers: partner_headers(key:, content_type: nil)
  end

  # Posts +body+ as the raw request body (a String is sent as is, anything else as JSON).
  def partner_post(path, body, key: PARTNER_KEY, content_type: "application/json")
    post path, params: body.is_a?(String) ? body : body.to_json, headers: partner_headers(key:, content_type:)
  end

  def partner_purchase(event_id, body, **options)
    partner_post "/api/partner/events/#{event_id}/purchases", body, **options
  end

  def purchase_body(buyer_email: "ana@example.com", card_number: VALID_CARD)
    { buyerEmail: buyer_email, cardNumber: card_number }
  end

  def json_body
    JSON.parse(response.body)
  end

  def assert_api_error(status, code)
    assert_response status
    assert_equal "application/json", response.media_type
    assert_equal({ "error" => code }, json_body)
  end

  # Everything written to Rails.logger (request log included) while the block runs.
  def capture_logs
    output = StringIO.new
    logger = ActiveSupport::Logger.new(output)
    Rails.logger.broadcast_to(logger)
    yield
    output.string
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end
end

ActiveSupport.on_load(:action_dispatch_integration_test) { include ApiParceirosHelpers }
