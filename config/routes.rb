Rails.application.routes.draw do
  # Health check: 200 when the app boots without exceptions, 500 otherwise.
  get "up" => "rails/health#show", as: :rails_health_check

  resource :session, only: %i[new create destroy]
  resource :registration, only: %i[new create]

  namespace :organizer do
    root "home#show"
  end

  root "events#index"
end
