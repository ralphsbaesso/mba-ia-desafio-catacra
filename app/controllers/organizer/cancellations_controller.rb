module Organizer
  # Cancels one of the organizer's own events (R11, R13). Another organizer's
  # event is a plain 404, without touching it.
  class CancellationsController < BaseController
    def create
      event = Current.user.events.fetch_by_public_id!(params[:event_public_id])

      case Events::Cancel.call(event).error
      when nil
        redirect_to organizer_event_path(event), notice: "Este evento foi cancelado.", status: :see_other
      when :already_cancelled
        redirect_to organizer_event_path(event), notice: "Este evento já foi cancelado.", status: :see_other
      else
        redirect_to organizer_event_path(event), alert: "Só é possível cancelar um evento publicado.", status: :see_other
      end
    end
  end
end
