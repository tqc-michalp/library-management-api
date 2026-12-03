# frozen_string_literal: true

require "rails_helper"

# Errors raised by the full middleware stack (routing, body parsing, unexpected exceptions)
# must use the same JSON envelope as domain errors (docs/API.md).
RSpec.describe "Error envelope" do
  let(:error) { response.parsed_body.fetch("error") }

  def expect_envelope(status, code)
    expect(response).to have_http_status(status)
    expect(response.media_type).to eq("application/json")
    expect(error).to include("code" => code, "details" => {})
  end

  it "answers unknown routes, including the root, with 404 not_found" do
    get "/"
    expect_envelope(:not_found, "not_found")

    delete "/api/v1/nope.xml"
    expect_envelope(:not_found, "not_found")

    post "/nope", params: "{", headers: { "CONTENT_TYPE" => "foo bar" } # broken request must not break the error page
    expect_envelope(:not_found, "not_found")
  end

  context "with a route that reads the request body" do
    before do
      stub_const("ProbeController", Class.new(ApplicationController) {
        def create = render(json: { data: params.expect(probe: [ :name ]) })
        def crash = raise("secret internal detail")
      })
    end

    around do |example|
      with_routing do |routes|
        routes.draw do
          post "/probe", to: "probe#create"
          get "/crash", to: "probe#crash"
        end
        example.run
      end
    end

    it "parses a valid JSON body" do
      post "/probe", params: '{"name": "ok"}', headers: { "CONTENT_TYPE" => "application/json" }

      expect(response).to have_http_status(:ok)
    end

    it "rejects a malformed JSON body with 400 bad_request" do
      post "/probe", params: '{"name": ', headers: { "CONTENT_TYPE" => "application/json" }

      expect_envelope(:bad_request, "bad_request")
      expect(error["message"]).to eq("Malformed request body")
    end

    it "rejects an invalid Content-Type header with 400 bad_request" do
      post "/probe", params: "name=x", headers: { "CONTENT_TYPE" => "foo bar" }

      expect_envelope(:bad_request, "bad_request")
      expect(error["message"]).to eq("Bad Request") # rendered by JsonExceptionsApp (config.action_dispatch.rescue_responses)
    end

    it "answers unexpected exceptions with 500 internal_error without leaking details" do
      Rails.application.env_config["action_dispatch.show_exceptions"] = :all
      get "/crash"

      expect_envelope(:internal_server_error, "internal_error")
      expect(response.body).not_to include("secret")
    ensure
      Rails.application.env_config["action_dispatch.show_exceptions"] = :rescuable
    end
  end
end
