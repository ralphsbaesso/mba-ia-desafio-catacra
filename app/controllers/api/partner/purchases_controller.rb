module Api
  module Partner
    # POST /api/partner/events/:event_id/purchases: same operation as the
    # storefront (Tickets::Purchase), which checks the errors in order:
    # invalid_request (422), event_not_available (404), sold_out (409).
    class PurchasesController < BaseController
      MAX_BODY_BYTES = 8.kilobytes
      ERROR_STATUSES = { invalid_request: :unprocessable_content, event_not_available: :not_found, sold_out: :conflict }.freeze

      def create
        body = purchase_body
        result = Tickets::Purchase.call(
          event_public_id: path_param(:event_id), buyer_email: body["buyerEmail"],
          card_number: body["cardNumber"], channel: "partner"
        )

        if result.success?
          ticket = result.ticket
          render json: { ticketId: ticket.public_id, code: ticket.code, status: ticket.status }, status: :accepted
        else
          render_error(ERROR_STATUSES.fetch(result.error), result.error.to_s)
        end
      end

      private
        # The JSON object sent as body, or an empty hash (missing fields, so
        # invalid_request) when it is empty, malformed, not an object or larger
        # than MAX_BODY_BYTES (not parsed; at most MAX_BODY_BYTES + 1 bytes are
        # read). Neither the body nor the parser message is logged.
        def purchase_body
          raw = read_body
          return {} unless raw

          parsed = JSON.parse(raw)
          parsed.is_a?(Hash) ? parsed : {}
        rescue JSON::ParserError, EncodingError
          {}
        end

        def read_body
          return if request.content_length.to_i > MAX_BODY_BYTES

          io = request.body
          io.rewind if io.respond_to?(:rewind)
          raw = io.read(MAX_BODY_BYTES + 1).to_s
          raw unless raw.bytesize > MAX_BODY_BYTES
        end
    end
  end
end
