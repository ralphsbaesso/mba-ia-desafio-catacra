module Tickets
  # Buys one ticket (storefront and partner API). Errors, checked in this order:
  #
  # - :invalid_request      buyer_email, card_number or channel malformed (no database access)
  # - :event_not_available  event missing, draft, cancelled or malformed id
  # - :sold_out             no seat left (R05)
  #
  # R07: the seat check and the insert run under the event row lock
  # (SELECT ... FOR UPDATE), re-reading the event and counting the occupied seats
  # inside it, so concurrent purchases of the same event are serialized and never
  # oversell. The gateway job is enqueued in the same transaction.
  class Purchase
    Result = Data.define(:ticket, :error) do
      def success?
        error.nil?
      end
    end

    CARD_NUMBER_FORMAT = /\A\d{16}\z/
    MAX_EMAIL_LENGTH = 254

    def self.call(...)
      new(...).call
    end

    def initialize(event_public_id:, buyer_email:, card_number:, channel:, user: nil)
      @event_public_id = event_public_id
      @buyer_email = buyer_email
      @card_number = card_number
      @channel = channel
      @user = user
    end

    def call
      return failure(:invalid_request) unless valid_request?

      event = Event.on_sale.fetch_by_public_id!(@event_public_id)
      gateway = PaymentGateway::Simulated.response_for(@card_number)

      result = event.with_lock do
        next failure(:event_not_available) unless event.published?
        next failure(:sold_out) unless event.seats_available.positive?

        ticket = Ticket.create_with_unique_identifiers!(
          event:, user: @user, buyer_email: @buyer_email, channel: @channel,
          price_cents: event.price_cents, card_last4: @card_number.last(4)
        )
        GatewayResponseJob.set(wait: gateway.delay.seconds).perform_later(ticket.id, gateway.approved)
        Result.new(ticket:, error: nil)
      end

      Rails.logger.info("[ticket] #{result.ticket.public_id} none -> pending (#{@channel})") if result.success?
      result
    rescue ActiveRecord::RecordNotFound
      failure(:event_not_available)
    end

    private
      def valid_request?
        @buyer_email.is_a?(String) && @card_number.is_a?(String) &&
          @buyer_email.valid_encoding? && @card_number.valid_encoding? &&
          @buyer_email.length <= MAX_EMAIL_LENGTH && @buyer_email.match?(URI::MailTo::EMAIL_REGEXP) &&
          @card_number.match?(CARD_NUMBER_FORMAT) &&
          Ticket::CHANNELS.include?(@channel) &&
          (@user.nil? || @user.is_a?(User))
      end

      def failure(error)
        Result.new(ticket: nil, error:)
      end
  end
end
