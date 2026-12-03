# frozen_string_literal: true

require "rails_helper"

RSpec.describe ApplicationController, type: :controller do
  conflict_error = Class.new(ApplicationError) do
    self.status = :conflict
    self.code = "something_conflicting"
  end

  controller do
    define_method(:domain_error) { raise conflict_error.new("Nope", details: { id: "1" }) }
    def not_found = raise(ActiveRecord::RecordNotFound.new("missing", "Book"))
    def missing_param = params.expect(book: [ :title ])
    def malformed = raise(ActionDispatch::Http::Parameters::ParseError, "unexpected token")
    def not_unique = raise(ActiveRecord::RecordNotUnique)

    def invalid
      record = Class.new { include ActiveModel::Model; attr_accessor :title; def self.name = "Thing" }.new
      record.errors.add(:title, :blank)
      raise ActiveRecord::RecordInvalid, record
    end
  end

  before do
    routes.draw do
      %w[domain_error not_found missing_param malformed not_unique invalid].each do |action|
        get action, to: "anonymous##{action}"
      end
    end
  end

  def error_body = response.parsed_body.fetch("error")

  it "renders ApplicationError subclasses with their status, code and details" do
    get :domain_error

    expect(response).to have_http_status(:conflict)
    expect(error_body).to eq("code" => "something_conflicting", "message" => "Nope", "details" => { "id" => "1" })
  end

  it "maps RecordNotFound to 404 not_found naming the model" do
    get :not_found

    expect(response).to have_http_status(:not_found)
    expect(error_body).to include("code" => "not_found", "message" => "Book not found", "details" => {})
  end

  it "maps a missing parameter to 400 bad_request" do
    get :missing_param

    expect(response).to have_http_status(:bad_request)
    expect(error_body).to include("code" => "bad_request", "details" => { "param" => "book" })
  end

  it "maps a malformed body to 400 bad_request" do
    get :malformed

    expect(response).to have_http_status(:bad_request)
    expect(error_body["code"]).to eq("bad_request")
  end

  it "lets a RecordNotUnique from an unmapped index through as an unexpected error" do
    expect { get :not_unique }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "maps every unique index of books and readers to the field its uniqueness validation reports" do
    unique_indexes = %w[books readers].flat_map do |table|
      ActiveRecord::Base.connection.indexes(table).select(&:unique).map { [ it.name, it.columns.map(&:to_sym) ] }
    end

    expect(unique_indexes.to_h { |name, columns| [ name, columns.sole ] }).to eq(described_class::UNIQUE_INDEX_FIELDS)
  end

  it "maps RecordInvalid to 422 validation_failed with per-field details" do
    get :invalid

    expect(response).to have_http_status(:unprocessable_content)
    expect(error_body).to include("code" => "validation_failed", "details" => { "title" => [ "can't be blank" ] })
  end
end
