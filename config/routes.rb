Rails.application.routes.draw do
  # Health check: 200 when the app boots without exceptions, 500 otherwise.
  get "up" => "rails/health#show", as: :rails_health_check

  root "events#index"
end
