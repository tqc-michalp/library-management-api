# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Infrastructure" do
  it "reports health on /up" do
    get "/up"

    expect(response).to have_http_status(:ok)
  end

  it "serves the OpenAPI document and Swagger UI" do
    get "/api-docs/openapi.yaml"

    expect(response).to have_http_status(:ok)
    expect(YAML.safe_load(response.body)).to include("openapi" => "3.1.0")

    get "/api-docs/index.html"

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("/api-docs/openapi.yaml")
  end
end
