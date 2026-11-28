module Organizer
  # Every controller under /organizer inherits from this one: visitors are sent to
  # the login page (require_authentication) and participants get a plain 404.
  class BaseController < ApplicationController
    before_action :require_organizer

    private
      def require_organizer
        return if Current.user&.organizer?

        render file: Rails.public_path.join("404.html"), status: :not_found, layout: false
      end
  end
end
