module Organizer
  # Cancels one of the organizer's own events (R11, R13). Another organizer's
  # event is a plain 404, without touching it.
  class CancellationsController < BaseController
    def create
      event = Current.user.events.fetch_by_public_id!(params[:event_public_id])

      if Events::Cancel.call(event).success?
        redirect_to organizer_event_path(event), notice: "Este evento foi cancelado.", status: :see_other
      else
        redirect_to organizer_event_path(event), alert: "Este evento não pode ser cancelado.", status: :see_other
      end
    end
  end
end
