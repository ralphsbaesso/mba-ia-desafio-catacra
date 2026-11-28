module Api
  module Partner
    # GET /api/partner/events: events on sale (R02) with their available seats (R05).
    class EventsController < BaseController
      def index
        events = Event.on_sale.with_seat_counts.order(:starts_at, :id).map do |event|
          { id: event.public_id, name: event.name, startsAt: event.starts_at.in_time_zone.iso8601,
            priceCents: event.price_cents, availableSeats: event.seats_available }
        end
        render json: events
      end
    end
  end
end
