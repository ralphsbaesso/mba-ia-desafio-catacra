# Test helpers for the F06 check-in feature.
module CheckInHelpers
  # Posts a check-in for +event+ as the signed-in user (code sent as check_in[code]).
  def post_check_in(event, code)
    post organizer_event_check_ins_path(event), params: { check_in: { code: } }
  end

  # Text shown inside #check-in-result on the current page.
  def check_in_result_text
    css_select("#check-in-result").map { |node| node.text.strip }.join
  end
end

ActiveSupport.on_load(:action_dispatch_integration_test) { include CheckInHelpers }
