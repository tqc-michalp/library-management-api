require "rails_helper"

RSpec.describe "Infrastructure" do
  it "reports health on /up" do
    get "/up"

    expect(response).to have_http_status(:ok)
  end
end
