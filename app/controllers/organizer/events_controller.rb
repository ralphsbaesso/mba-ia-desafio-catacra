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
      @event.form_input = event_input

      if @event.save
        redirect_to organizer_event_path(@event), notice: "Evento criado como rascunho."
      else
        render :new, status: :unprocessable_entity
      end
    end

    def show
    end

    def update
      if @event.update_from_form(event_input)
        redirect_to organizer_event_path(@event), notice: "Evento atualizado.", status: :see_other
      else
        render :show, status: :unprocessable_entity
      end
    end

    private
      def set_event
        @event = Current.user.events.find_by_public_id!(params[:public_id])
      end

      # Raw form input; Event#form_input= reads only the form fields and rejects
      # values that are not text. Anything other than a nested hash counts as empty.
      def event_input
        input = params[:event]
        input.is_a?(ActionController::Parameters) ? input.slice(*Event::FORM_FIELDS) : {}
      end
  end
end
