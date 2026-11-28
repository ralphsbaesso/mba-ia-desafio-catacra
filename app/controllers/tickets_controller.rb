# "Meus ingressos": the logged-in user's own tickets, newest first.
class TicketsController < ApplicationController
  def index
    @tickets = Current.user.tickets.includes(:event).order(created_at: :desc, id: :desc)
  end
end
