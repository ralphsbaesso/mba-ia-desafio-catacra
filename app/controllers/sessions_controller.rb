class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[new create]
  before_action :redirect_if_authenticated, only: :new
  # Raised from the generator default (10): evaluators log in repeatedly from the same IP.
  rate_limit to: 100, within: 3.minutes, only: :create,
             with: -> { redirect_to new_session_path, alert: "Muitas tentativas. Tente novamente mais tarde." }

  def new
  end

  def create
    if user = User.authenticate_by(params.permit(:email_address, :password))
      start_new_session_for user
      redirect_to after_login_url_for(user)
    else
      redirect_to new_session_path, alert: "E-mail ou senha inválidos"
    end
  end

  def destroy
    terminate_session
    redirect_to root_path, status: :see_other, notice: "Você saiu da sua conta."
  end

  private
    def after_login_url_for(user)
      return_to = session.delete(:return_to_after_authenticating)
      user.organizer? ? organizer_root_path : (return_to || root_path)
    end
end
