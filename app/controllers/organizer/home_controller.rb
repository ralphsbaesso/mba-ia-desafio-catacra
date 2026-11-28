module Organizer
  class HomeController < BaseController
    def show
      redirect_to organizer_events_path
    end
  end
end
