class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[new create]
  before_action :redirect_if_authenticated, only: :new
  # Raised from the generator default (10): evaluators log in repeatedly from the same IP.
  rate_limit to: 100, within: 3.minutes, only: :create,
             with: -> { redirect_to new_session_path(return_to: stored_return_path), alert: "Muitas tentativas. Tente novamente mais tarde." }

  # ?return_to=/internal/path (for example from the event page) is kept for
  # after the login; opening the page without it clears an old return.
  def new
    remember_return_path(params[:return_to])
  end

  def create
    email_address = string_param(:email_address)
    password = string_param(:password)
    user = User.authenticate_by(email_address:, password:) if email_address.present? && password.present?

    if user
      start_new_session_for user
      redirect_to after_login_url_for(user)
    else
      # Kept in the flash (not the URL) so the form comes back filled in.
      # Truncated so a huge value cannot overflow the cookie session.
      flash[:email_address] = email_address.truncate(254, omission: "") if email_address.present?
      redirect_to new_session_path(return_to: stored_return_path), alert: "E-mail ou senha inválidos"
    end
  end

  def destroy
    terminate_session
    redirect_to root_path, status: :see_other, notice: "Você saiu da sua conta."
  end

  private
    # Missing, array or hash values (and strings with a null byte, which
    # PostgreSQL rejects) count as blank credentials.
    def string_param(key)
      value = params[key]
      value.is_a?(String) && !value.include?("\0") ? value : ""
    end

    def after_login_url_for(user)
      return_to = session.delete(:return_to_after_authenticating)
      user.organizer? ? organizer_root_path : (return_to || root_path)
    end
end
