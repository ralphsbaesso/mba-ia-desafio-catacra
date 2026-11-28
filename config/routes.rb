Rails.application.routes.draw do
  # Health check: 200 when the app boots without exceptions, 500 otherwise.
  get "up" => "rails/health#show", as: :rails_health_check

  resource :session, only: %i[new create destroy]
  resource :registration, only: %i[new create]

  resources :events, only: :show, param: :public_id do
    resources :purchases, only: :create
  end
  resources :tickets, only: :index

  namespace :organizer do
    root "home#show"
    resources :events, only: %i[index new create show update], param: :public_id do
      resource :publication, only: :create
      resources :check_ins, only: :create # F06
      resource :cancellation, only: :create # F07
    end
  end

  # F05: partner API. Controllers read the ids from request.path_parameters.
  namespace :api do
    namespace :partner do
      resources :events, only: :index do
        resources :purchases, only: :create
      end
      resources :tickets, only: :show, param: :ticket_id
    end
  end

  root "events#index"
end
