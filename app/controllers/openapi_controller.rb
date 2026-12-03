# frozen_string_literal: true

# Serves the generated OpenAPI document for Swagger UI (/api-docs).
class OpenapiController < ActionController::API
  def show
    send_file Rails.root.join("docs/openapi.yaml"), type: "application/yaml", disposition: :inline
  end
end
