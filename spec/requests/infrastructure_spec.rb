require "rails_helper"

RSpec.describe "Infrastructure" do
  it "reports health on /up" do
    get "/up"

    expect(response).to have_http_status(:ok)
  end

  it "renders the JSON error envelope for unknown routes" do
    post "/api/v1/nope.xml"

    expect(response).to have_http_status(:not_found)
    expect(response.media_type).to eq("application/json")
    expect(response.parsed_body).to eq("error" => { "code" => "not_found", "message" => "Route not found", "details" => {} })
  end
end
