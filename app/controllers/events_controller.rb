# Public storefront. The list shows events on sale that have not started yet;
# the public page (and the purchase) follow Event.on_sale only.
class EventsController < ApplicationController
  allow_unauthenticated_access

  def index
    @events = Event.on_sale.upcoming.with_seat_counts.order(:starts_at, :id)
  end

  def show
    @event = Event.on_sale.fetch_by_public_id!(params[:public_id])
  end
end
