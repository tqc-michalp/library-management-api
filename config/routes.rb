Rails.application.routes.draw do
  # Liveness check: 200 if the app boots without exceptions, otherwise 500.
  get "up" => "rails/health#show", as: :rails_health_check

  # Must stay last: JSON 404 for anything not matched above.
  match "*path", to: "errors#not_found", via: :all, format: false
end
