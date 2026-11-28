module Api
  module Partner
    # GET /api/partner/tickets/:ticket_id: any ticket, from any sales channel.
    class TicketsController < BaseController
      def show
        ticket = Ticket.fetch_by_public_id(path_param(:ticket_id))
        return render_error(:not_found, "ticket_not_found") unless ticket

        render json: { ticketId: ticket.public_id, code: ticket.code, eventId: ticket.event.public_id,
                       status: ticket.status, checkedIn: ticket.checked_in? }
      end
    end
  end
end
