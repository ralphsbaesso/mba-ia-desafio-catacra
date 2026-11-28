module Organizer
  # Events of the logged-in organizer. Every lookup goes through Current.user.events,
  # so another organizer's event is a plain 404.
  class EventsController < BaseController
    before_action :set_event, only: %i[show update]

    def index
      @events = Current.user.events.order(:starts_at, :id)
    end

    def new
      @event = Current.user.events.new
    end

    def create
      @event = Current.user.events.new
      @event.form_input = params[:event]

      if @event.save
        redirect_to organizer_event_path(@event), notice: "Evento criado como rascunho."
      else
        render :new, status: :unprocessable_entity
      end
    end

    def show
    end

    def update
      if @event.update_from_form(params[:event])
        redirect_to organizer_event_path(@event), notice: "Evento atualizado.", status: :see_other
      else
        render :show, status: :unprocessable_entity
      end
    end

    private
      def set_event
        @event = Current.user.events.fetch_by_public_id!(params[:public_id])
      end
  end
end
