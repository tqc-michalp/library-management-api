# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "Books", type: :request do
  def error = response.parsed_body.fetch("error")

  path "/api/v1/books" do
    get "List books" do
      tags "Books"
      produces "application/json"
      description "Ordered by serial number. Each book carries its status and, when borrowed, the current borrowing."
      parameter name: :status, in: :query, required: false, schema: { type: :string, enum: %w[available borrowed] }
      parameter name: :q, in: :query, required: false, description: "Case-insensitive substring of title or author",
        schema: { type: :string }
      parameter name: :page, in: :query, required: false, schema: { type: :integer, minimum: 1, default: 1 }
      parameter name: :per_page, in: :query, required: false, schema: { type: :integer, minimum: 1, maximum: 100, default: 25 }

      before { create(:book, serial_number: "000002", title: "Quo Vadis", author: "Henryk Sienkiewicz") }

      let!(:borrowed) { create(:book, serial_number: "000001", title: "Solaris", author: "Stanisław Lem") }
      let!(:borrowing) do
        travel_to(Time.zone.local(2026, 1, 10, 12, 0)) { create(:borrowing, book: borrowed) }
      end

      before { travel_to Time.zone.local(2026, 2, 20, 9, 0) }

      response "200", "books with status and current borrowing" do
        schema OpenapiSchemas.list("Book")

        run_test! do
          data = response.parsed_body["data"]
          expect(data.pluck("serial_number")).to eq(%w[000001 000002])
          expect(data.first).to include(
            "status" => "borrowed",
            "current_borrowing" => {
              "reader" => ReaderSerializer.summary(borrowing.reader).stringify_keys,
              "borrowed_at" => "2026-01-10T12:00:00.000+01:00",
              "due_at" => "2026-02-09T12:00:00.000+01:00",
              "returned_at" => nil,
              "overdue" => true
            }
          )
          expect(data.second).to include("status" => "available", "current_borrowing" => nil)
          expect(response.parsed_body["meta"]).to eq("page" => 1, "per_page" => 25, "total_count" => 2, "total_pages" => 1)
        end
      end

      response "400", "invalid query parameter" do
        schema OpenapiSchemas.error("bad_request")
        let(:status) { "lost" }

        run_test! { expect(error).to include("code" => "bad_request", "details" => { "param" => "status" }) }
      end
    end

    post "Add a book" do
      tags "Books"
      consumes "application/json"
      produces "application/json"
      parameter name: :book, in: :body, schema: OpenapiSchemas.ref("BookInput")

      let(:book) { { serial_number: "004217", title: "Solaris", author: "Stanisław Lem" } }

      response "201", "book created" do
        schema OpenapiSchemas.data(OpenapiSchemas.ref("Book"))

        run_test! do
          expect(response.parsed_body["data"]).to eq(
            "serial_number" => "004217", "title" => "Solaris", "author" => "Stanisław Lem",
            "status" => "available", "current_borrowing" => nil
          )
        end
      end

      response "400", "missing body" do
        schema OpenapiSchemas.error("bad_request")
        let(:book) { {} }

        run_test! { expect(error).to include("code" => "bad_request", "details" => { "param" => "book" }) }
      end

      response "422", "validation failed" do
        schema OpenapiSchemas.error("validation_failed")
        let(:book) { { serial_number: "4217", title: "", author: "Lem" } }
        before { create(:book, serial_number: "004217") }

        run_test! do
          expect(error).to include(
            "code" => "validation_failed",
            "details" => { "serial_number" => [ "must be exactly six digits" ], "title" => [ "can't be blank" ] }
          )
        end
      end
    end
  end

  path "/api/v1/books/{serial_number}" do
    parameter name: :serial_number, in: :path, schema: OpenapiSchemas::SIX_DIGITS

    get "Show a book with its full borrowing history" do
      tags "Books"
      produces "application/json"

      let(:book) { create(:book) }
      let(:serial_number) { book.serial_number }

      response "200", "book with current borrowing and history, newest first" do
        schema OpenapiSchemas.data(OpenapiSchemas.ref("BookWithHistory"))
        let!(:oldest) { create(:borrowing, :returned, book:, borrowed_at: 90.days.ago) }
        let!(:older) { create(:borrowing, :returned, book:, borrowed_at: 40.days.ago) }
        let!(:current) { create(:borrowing, book:, borrowed_at: 2.days.ago) }

        run_test! do
          data = response.parsed_body["data"]
          expect(data["status"]).to eq("borrowed")
          expect(data["current_borrowing"]["reader"]["card_number"]).to eq(current.reader.card_number)
          expect(data["borrowings"].pluck("reader").pluck("card_number"))
            .to eq([ current, older, oldest ].map { it.reader.card_number })
          expect(data["borrowings"].last["returned_at"]).to be_present
        end
      end

      response "404", "book not found" do
        schema OpenapiSchemas.error("not_found")
        let(:serial_number) { "999999" }

        run_test! { expect(error).to include("code" => "not_found", "message" => "Book not found") }
      end
    end

    delete "Delete a book (and its history)" do
      tags "Books"
      produces "application/json"

      let(:book) { create(:book) }
      let(:serial_number) { book.serial_number }

      response "204", "book deleted" do
        before { create(:borrowing, :returned, book:) }

        run_test! do
          expect(Book.exists?(book.id)).to be(false)
          expect(Borrowing.where(book_id: book.id)).to be_empty
        end
      end

      response "404", "book not found" do
        schema OpenapiSchemas.error("not_found")
        let(:serial_number) { "999999" }

        run_test! { expect(error["code"]).to eq("not_found") }
      end

      response "409", "book is currently borrowed" do
        schema OpenapiSchemas.error("book_currently_borrowed")
        before { create(:borrowing, book:) }

        run_test! do
          expect(error).to include("code" => "book_currently_borrowed", "details" => { "serial_number" => book.serial_number })
          expect(Book.exists?(book.id)).to be(true)
        end
      end
    end
  end

  describe "listing" do
    let!(:lem) { create(:book, serial_number: "000001", title: "Solaris", author: "Stanisław Lem") }

    before do
      create(:book, serial_number: "000002", title: "Quo Vadis", author: "Henryk Sienkiewicz")
      create(:book, serial_number: "000003", title: "Ferdydurke", author: "Witold Gombrowicz")
    end

    def serial_numbers = response.parsed_body["data"].pluck("serial_number")

    before { create(:borrowing, book: lem) }

    it "filters by status" do
      get "/api/v1/books", params: { status: "available" }
      expect(serial_numbers).to eq(%w[000002 000003])

      get "/api/v1/books", params: { status: "borrowed" }
      expect(serial_numbers).to eq(%w[000001])
    end

    it "searches title or author, combined with the status filter" do
      get "/api/v1/books", params: { q: "WICZ" }
      expect(serial_numbers).to eq(%w[000002 000003])

      get "/api/v1/books", params: { q: "o", status: "borrowed" }
      expect(serial_numbers).to eq(%w[000001])
    end

    it "paginates" do
      get "/api/v1/books", params: { page: 2, per_page: 2 }

      expect(serial_numbers).to eq(%w[000003])
      expect(response.parsed_body["meta"]).to eq("page" => 2, "per_page" => 2, "total_count" => 3, "total_pages" => 2)
    end
  end

  describe "request handling" do
    it "rejects a malformed JSON body" do
      post "/api/v1/books", params: '{"title": ', headers: { "CONTENT_TYPE" => "application/json" }

      expect(response).to have_http_status(:bad_request)
      expect(error).to include("code" => "bad_request", "message" => "Malformed request body")
    end

    it "reports a lost uniqueness race like the validation would (422, not 409)" do
      create(:book, serial_number: "004217")
      # Simulates a concurrent insert committed after this request's uniqueness validation passed.
      allow(Book.validators_on(:serial_number).grep(ActiveRecord::Validations::UniquenessValidator).sole)
        .to receive(:validate_each)

      post "/api/v1/books", params: { serial_number: "004217", title: "Solaris", author: "Lem" }, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(error).to eq("code" => "validation_failed", "message" => "Validation failed",
                          "details" => { "serial_number" => [ "has already been taken" ] })
    end

    it "rejects non-string attributes instead of coercing or dropping them" do
      valid = { serial_number: "004217", title: "Solaris", author: "Lem" }
      [ { serial_number: 4217 }, { title: { "a" => 1 } }, { author: [ "x" ] }, { title: true } ].each do |attributes|
        post "/api/v1/books", params: valid.merge(attributes), as: :json

        expect(response).to have_http_status(:bad_request), attributes.inspect
        expect(error).to include("code" => "bad_request", "details" => { "param" => attributes.keys.first.to_s })
      end
      expect(Book.count).to eq(0)
    end

    it "rejects null bytes in the body, query and path with 400 instead of reaching the database" do
      post "/api/v1/books", params: { serial_number: "004217", title: "a\u0000b", author: "Lem" }, as: :json
      expect(response).to have_http_status(:bad_request)
      expect(error).to include("code" => "bad_request", "details" => { "param" => "title" })

      post "/api/v1/books", params: { book: { serial_number: "004217", title: "a\u0000b", author: "Lem" } }, as: :json
      expect(error).to include("code" => "bad_request", "details" => { "param" => "title" })

      get "/api/v1/books?q=%00"
      expect(response).to have_http_status(:bad_request)
      expect(error["details"]).to eq("param" => "q")

      get "/api/v1/books/%00"
      expect(response).to have_http_status(:bad_request)
      expect(error["details"]).to eq("param" => "serial_number")
    end

    it "rejects a title made only of invisible characters like a blank one" do
      post "/api/v1/books", params: { serial_number: "004217", title: "\u200B", author: "Lem" }, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "details", "title")).to eq([ "can't be blank" ])
    end

    it "accepts a body wrapped in the resource name" do
      post "/api/v1/books", params: { book: { serial_number: "000777", title: "Ferdydurke", author: "Witold Gombrowicz" } }, as: :json

      expect(response).to have_http_status(:created)
    end

    it "rejects out-of-range pagination" do
      [ { per_page: 101 }, { per_page: 0 }, { page: "abc" }, { page: [ 1 ] } ].each do |params|
        get "/api/v1/books", params: params

        expect(response).to have_http_status(:bad_request), params.inspect
        expect(response.parsed_body.dig("error", "details", "param")).to eq(params.keys.first.to_s)
      end
    end

    it "lists books in a constant number of queries" do
      create_list(:borrowing, 2)
      get "/api/v1/books" # warm up
      queries_for_two = count_queries { get "/api/v1/books" }

      create_list(:borrowing, 3)
      create(:book)
      queries_for_six = count_queries { get "/api/v1/books" }

      expect(queries_for_six).to eq(queries_for_two)
      expect(queries_for_six).to be <= 4
    end

    it "shows a book with its history in a constant number of queries" do
      book = create(:book)
      create(:borrowing, :returned, book:, borrowed_at: 60.days.ago)
      get "/api/v1/books/#{book.serial_number}" # warm up
      queries_for_one = count_queries { get "/api/v1/books/#{book.serial_number}" }

      create_list(:borrowing, 3, :returned, book:, borrowed_at: 50.days.ago)
      create(:borrowing, book:)
      queries_for_five = count_queries { get "/api/v1/books/#{book.serial_number}" }

      expect(queries_for_five).to eq(queries_for_one)
      expect(queries_for_five).to be <= 3 # book, its borrowings (the active one included), their readers
    end
  end
end
