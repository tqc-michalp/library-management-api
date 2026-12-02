Rails.application.routes.draw do
  # Liveness check: 200 if the app boots without exceptions, otherwise 500.
  get "up" => "rails/health#show", as: :rails_health_check

  # Nothing lives at the root: answer with the JSON 404 envelope (development would show the Rails welcome page).
  root to: ->(_env) { JsonExceptionsApp.call("PATH_INFO" => "/404") }
end
