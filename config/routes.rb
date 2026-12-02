Rails.application.routes.draw do
  # Liveness check: 200 if the app boots without exceptions, otherwise 500.
  get "up" => "rails/health#show", as: :rails_health_check
end
