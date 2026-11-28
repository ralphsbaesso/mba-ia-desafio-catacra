class RegistrationsController < ApplicationController
  allow_unauthenticated_access
  before_action :redirect_if_authenticated

  # ?return_to=/internal/path (for example from the event page) is kept for
  # after the sign-up; opening the page without it clears an old return.
  def new
    remember_return_path(params[:return_to])
    @user = User.new
  end

  def create
    # Self sign-up always creates a participant: role is never read from params.
    @user = User.new(registration_params.merge(role: "participant"))

    if save_user
      start_new_session_for @user
      redirect_to session.delete(:return_to_after_authenticating) || root_path, notice: "Conta criada. Boas-vindas, #{@user.name}!"
    else
      render :new, status: :unprocessable_entity
    end
  end

  private
    # The unique index catches a concurrent sign-up that passed the uniqueness validation.
    def save_user
      @user.save
    rescue ActiveRecord::RecordNotUnique
      @user.errors.add(:email_address, :taken)
      false
    end

    def registration_params
      params.expect(user: %i[name email_address password])
    end
end
