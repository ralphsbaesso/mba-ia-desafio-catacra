# Storefront purchase: only logged-in participants buy. The business rules live
# in Tickets::Purchase; this controller only translates its result.
class PurchasesController < ApplicationController
  allow_unauthenticated_access
  before_action :require_participant

  def create
    result = Tickets::Purchase.call(
      event_public_id: params[:event_public_id], buyer_email: Current.user.email_address,
      card_number: card_number_param, channel: "storefront", user: Current.user
    )

    if result.success?
      redirect_to tickets_path, notice: "Compra recebida: o ingresso fica pendente até a resposta do pagamento."
    else
      case result.error
      when :sold_out then redirect_to event_path(params[:event_public_id]), alert: "Ingressos esgotados"
      when :invalid_request then redirect_to event_path(params[:event_public_id]), alert: "Número de cartão inválido"
      else raise ActiveRecord::RecordNotFound
      end
    end
  end

  private
    # Visitors go to the login page and come back to the event page afterwards.
    def require_participant
      unless authenticated?
        remember_return_path(event_path(params[:event_public_id]))
        return redirect_to new_session_path, alert: "Entre para continuar."
      end
      return if Current.user.participant?

      redirect_to event_path(params[:event_public_id]), alert: "Somente participantes podem comprar ingressos"
    end

    # purchase[card_number] as sent; anything that is not text is rejected by Tickets::Purchase.
    def card_number_param
      purchase = params[:purchase]
      purchase[:card_number] if purchase.is_a?(ActionController::Parameters)
    end
end
