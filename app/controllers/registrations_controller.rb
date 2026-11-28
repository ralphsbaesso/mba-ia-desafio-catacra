class RegistrationsController < ApplicationController
  allow_unauthenticated_access
  before_action :redirect_if_authenticated

  def new
    @user = User.new
  end

  def create
    # Self sign-up always creates a participant: role is never read from params.
    @user = User.new(registration_params.merge(role: "participant"))

    if @user.save
      start_new_session_for @user
      redirect_to root_path, notice: "Conta criada. Boas-vindas, #{@user.name}!"
    else
      render :new, status: :unprocessable_entity
    end
  end

  private
    def registration_params
      params.expect(user: %i[name email_address password])
    end
end
