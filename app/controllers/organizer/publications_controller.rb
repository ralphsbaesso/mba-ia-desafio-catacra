module Organizer
  class PublicationsController < BaseController
    def create
      event = Current.user.events.fetch_by_public_id!(params[:event_public_id])

      if event.publish!
        redirect_to organizer_event_path(event), notice: "Evento publicado."
      else
        redirect_to organizer_event_path(event), alert: event.errors.full_messages.to_sentence
      end
    end
  end
end
