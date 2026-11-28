Rails.application.routes.draw do
  # Health check: 200 when the app boots without exceptions, 500 otherwise.
  get "up" => "rails/health#show", as: :rails_health_check

  resource :session, only: %i[new create destroy]
  resource :registration, only: %i[new create]

  resources :events, only: :show, param: :public_id

  namespace :organizer do
    root "home#show"
    resources :events, only: %i[index new create show update], param: :public_id do
      resource :publication, only: :create
    end
  end

  root "events#index"
end
