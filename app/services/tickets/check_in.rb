module Tickets
  # Door check-in of a ticket code for one event (R10). Returns the first true
  # situation, in this order:
  #
  # - :invalid          code missing, malformed or not a ticket of this event
  # - :event_cancelled  the event is cancelled
  # - :not_confirmed    the ticket is not confirmed
  # - :already_used     the ticket was already checked in
  # - :granted          entry allowed (checked_in_at recorded)
  #
  # The lookup always starts from event.tickets, so a code of another event is
  # indistinguishable from a missing one. The check-in itself is a single
  # conditional UPDATE (status = 'confirmed' AND checked_in_at IS NULL) decided
  # by the number of rows: of two simultaneous check-ins of the same code, only
  # one is granted. The status does not change, so Ticket#transition! is not used.
  class CheckIn
    MESSAGES = {
      invalid: "Ingresso inválido para este evento",
      event_cancelled: "Evento cancelado",
      not_confirmed: "Ingresso não confirmado",
      already_used: "Ingresso já utilizado",
      granted: "Entrada liberada"
    }.freeze

    # Anything longer is not a code, even after stripping spaces.
    MAX_INPUT_LENGTH = 100

    def self.call(event:, code:)
      ticket = find_ticket(event, normalize(code))
      return :invalid unless ticket
      return :event_cancelled if event.reload.cancelled?
      return :not_confirmed unless ticket.confirmed?

      now = Time.current
      updated = Ticket.where(id: ticket.id, status: "confirmed", checked_in_at: nil)
                      .update_all(checked_in_at: now, updated_at: now)
      if updated == 1
        Rails.logger.info("[ticket] #{ticket.public_id} checked in")
        :granted
      else
        :already_used
      end
    end

    # Upcased code without surrounding spaces, or nil for anything that is not
    # text in the ticket code format (other types, null bytes, invalid encoding).
    def self.normalize(code)
      return unless code.is_a?(String) && code.length <= MAX_INPUT_LENGTH && code.valid_encoding?
      # String#strip also removes null bytes; a code carrying one is not a code.
      return if code.include?("\0")

      normalized = code.strip.upcase
      normalized if normalized.match?(Ticket::CODE_FORMAT)
    end

    def self.find_ticket(event, code)
      event.tickets.find_by(code:) if code
    end
    private_class_method :find_ticket
  end
end
