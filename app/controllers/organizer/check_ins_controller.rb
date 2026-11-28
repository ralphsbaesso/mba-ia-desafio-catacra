module Organizer
  # Door check-in on the management page (R10). Only the owner gets here: the
  # event is loaded through Current.user.events, so any other event is a 404.
  # POST-redirect-GET: the result travels in flash[:check_in], so reloading the
  # page never repeats the check-in.
  class CheckInsController < BaseController
    def create
      event = Current.user.events.fetch_by_public_id!(params[:event_public_id])
      result = Tickets::CheckIn.call(event:, code: submitted_code)

      redirect_to organizer_event_path(event), flash: { check_in: Tickets::CheckIn::MESSAGES.fetch(result) },
                                               status: :see_other
    end

    private
      # check_in[code] as sent; anything malformed (missing, array, hash) is
      # passed along and resolved as an invalid code by the operation.
      def submitted_code
        check_in = params[:check_in]
        check_in[:code] if check_in.is_a?(ActionController::Parameters)
      end
  end
end
