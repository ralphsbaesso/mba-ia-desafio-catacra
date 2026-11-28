# Public storefront: only events on sale (published) are listed or shown.
class EventsController < ApplicationController
  allow_unauthenticated_access

  def index
    @events = Event.on_sale.order(:starts_at, :id)
  end

  def show
    @event = Event.on_sale.find_by_public_id!(params[:public_id])
  end
end
