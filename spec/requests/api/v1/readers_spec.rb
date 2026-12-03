# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "Readers", type: :request do
  def error = response.parsed_body.fetch("error")

  path "/api/v1/readers" do
    get "List readers" do
      tags "Readers"
      produces "application/json"
      description "Ordered by card number."
      parameter name: :page, in: :query, required: false, schema: { type: :integer, minimum: 1, default: 1 }
      parameter name: :per_page, in: :query, required: false, schema: { type: :integer, minimum: 1, maximum: 100, default: 25 }

      before do
        create(:reader, card_number: "000002")
        create(:reader, card_number: "000001")
      end

      response "200", "readers page" do
        schema OpenapiSchemas.list("Reader")
        let(:per_page) { 1 }

        run_test! do
          expect(response.parsed_body["data"].pluck("card_number")).to eq(%w[000001])
          expect(response.parsed_body["meta"]).to include("total_count" => 2, "total_pages" => 2)
        end
      end

      response "400", "invalid pagination" do
        schema OpenapiSchemas.error("bad_request")
        let(:page) { 0 }

        run_test! { expect(error).to include("code" => "bad_request", "details" => { "param" => "page" }) }
      end
    end

    post "Register a reader" do
      tags "Readers"
      consumes "application/json"
      produces "application/json"
      parameter name: :reader, in: :body, schema: OpenapiSchemas.ref("ReaderInput")

      let(:reader) { { card_number: "000123", name: "Anna Nowak", email: "Anna@Example.com" } }

      response "201", "reader registered" do
        schema OpenapiSchemas.data(OpenapiSchemas.ref("Reader"))

        run_test! do
          expect(response.parsed_body["data"]).to eq("card_number" => "000123", "name" => "Anna Nowak", "email" => "anna@example.com")
        end
      end

      response "400", "missing body" do
        schema OpenapiSchemas.error("bad_request")
        let(:reader) { {} }

        run_test! { expect(error["code"]).to eq("bad_request") }
      end

      response "422", "validation failed" do
        schema OpenapiSchemas.error("validation_failed")
        before { create(:reader, email: "anna@example.com") }

        let(:reader) { { card_number: "12x", name: "Anna Nowak", email: "ANNA@example.com" } }

        run_test! do
          expect(error).to include(
            "code" => "validation_failed",
            "details" => { "card_number" => [ "must be exactly six digits" ], "email" => [ "has already been taken" ] }
          )
        end
      end
    end
  end

  path "/api/v1/readers/{card_number}" do
    parameter name: :card_number, in: :path, schema: OpenapiSchemas::SIX_DIGITS

    get "Show a reader with active borrowings" do
      tags "Readers"
      produces "application/json"

      let(:reader_record) { create(:reader) }
      let(:card_number) { reader_record.card_number }

      response "200", "reader with active borrowings, soonest due first" do
        schema OpenapiSchemas.data(OpenapiSchemas.ref("ReaderWithActiveBorrowings"))
        let!(:later) { create(:borrowing, reader: reader_record, borrowed_at: 1.day.ago) }
        let!(:sooner) { create(:borrowing, reader: reader_record, borrowed_at: 31.days.ago) }
        before { create(:borrowing, :returned, reader: reader_record) }

        run_test! do
          borrowings = response.parsed_body["data"]["active_borrowings"]
          expect(borrowings.map { it["book"]["serial_number"] }).to eq([ sooner, later ].map { it.book.serial_number })
          expect(borrowings.pluck("overdue")).to eq([ true, false ])
        end
      end

      response "404", "reader not found" do
        schema OpenapiSchemas.error("not_found")
        let(:card_number) { "999999" }

        run_test! { expect(error).to include("code" => "not_found", "message" => "Reader not found") }
      end
    end
  end

  describe "request handling" do
    it "reports a lost uniqueness race on email like the validation would (422, not 409)" do
      create(:reader, email: "anna@example.com")
      # Simulates a concurrent insert committed after this request's uniqueness validation passed.
      allow(Reader.validators_on(:email).grep(ActiveRecord::Validations::UniquenessValidator).sole)
        .to receive(:validate_each)

      post "/api/v1/readers", params: { card_number: "000123", name: "Anna", email: "ANNA@example.com" }, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(error).to include("code" => "validation_failed", "details" => { "email" => [ "has already been taken" ] })
    end

    it "rejects non-string attributes and null bytes with 400" do
      post "/api/v1/readers", params: { card_number: "000123", name: "Anna", email: [ "a@example.com" ] }, as: :json
      expect(response).to have_http_status(:bad_request)
      expect(error["details"]).to eq("param" => "email")

      get "/api/v1/readers/00000%00"
      expect(response).to have_http_status(:bad_request)
      expect(error["details"]).to eq("param" => "card_number")
    end

    it "lists readers in a constant number of queries" do
      create_list(:borrowing, 2)
      get "/api/v1/readers" # warm up
      queries_for_two = count_queries { get "/api/v1/readers" }

      create_list(:borrowing, 3)
      create(:reader)
      queries_for_six = count_queries { get "/api/v1/readers" }

      expect(queries_for_six).to eq(queries_for_two)
      expect(queries_for_six).to be <= 2
    end

    it "shows a reader with active borrowings in a constant number of queries" do
      reader = create(:reader)
      create(:borrowing, reader:)
      get "/api/v1/readers/#{reader.card_number}" # warm up
      queries_for_one = count_queries { get "/api/v1/readers/#{reader.card_number}" }

      create_list(:borrowing, 3, reader:)
      create(:borrowing, :returned, reader:)
      get "/api/v1/readers/#{reader.card_number}"
      expect(response.parsed_body.dig("data", "active_borrowings").size).to eq(4)

      expect(count_queries { get "/api/v1/readers/#{reader.card_number}" }).to eq(queries_for_one)
      expect(queries_for_one).to be <= 3
    end
  end
end
