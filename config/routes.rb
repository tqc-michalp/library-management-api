Rails.application.routes.draw do
  # Liveness check: 200 if the app boots without exceptions, otherwise 500.
  get "up" => "rails/health#show", as: :rails_health_check

  # Nothing lives at the root: answer with the JSON 404 envelope (development would show the Rails welcome page).
  root to: ->(_env) { JsonExceptionsApp.call("PATH_INFO" => "/404") }

  namespace :api do
    namespace :v1 do
      resources :books, only: %i[index show create destroy], param: :serial_number do
        member do
          post :borrow, to: "borrowings#create"
          post :return, to: "returns#create"
        end
      end
      resources :readers, only: %i[index show create], param: :card_number
    end
  end

  # OpenAPI document (docs/openapi.yaml) and Swagger UI.
  get "api-docs/openapi.yaml", to: "openapi#show", format: false
  mount Rswag::Ui::Engine => "/api-docs"
end
