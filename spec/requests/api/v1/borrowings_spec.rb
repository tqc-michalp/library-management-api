# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "Borrowing and returning", type: :request do
  def error = response.parsed_body.fetch("error")
  let(:book_record) { create(:book, serial_number: "004217") }
  let(:reader_record) { create(:reader, card_number: "000123") }
  let(:serial_number) { book_record.serial_number }

  path "/api/v1/books/{serial_number}/borrow" do
    parameter name: :serial_number, in: :path, schema: OpenapiSchemas::SIX_DIGITS

    post "Borrow a book" do
      tags "Borrowing"
      consumes "application/json"
      produces "application/json"
      description "Lends the book to the reader for 30 days."
      parameter name: :body, in: :body, schema: {
        type: :object, properties: { card_number: OpenapiSchemas::SIX_DIGITS }, required: %w[card_number]
      }

      let(:body) { { card_number: reader_record.card_number } }

      response "201", "book borrowed" do
        schema OpenapiSchemas.data(OpenapiSchemas.ref("Borrowing"))
        before { travel_to Time.zone.local(2026, 12, 2, 10, 15) }

        run_test! do
          expect(response.parsed_body["data"]).to eq(
            "book" => BookSerializer.summary(book_record).stringify_keys,
            "reader" => ReaderSerializer.summary(reader_record).stringify_keys,
            "borrowed_at" => "2026-12-02T10:15:00.000+01:00",
            "due_at" => "2027-01-01T10:15:00.000+01:00",
            "returned_at" => nil,
            "overdue" => false
          )
          expect(book_record).to be_borrowed
        end
      end

      response "400", "card_number missing" do
        schema OpenapiSchemas.error("bad_request")
        let(:body) { {} }

        run_test! { expect(error).to include("code" => "bad_request", "details" => { "param" => "card_number" }) }
      end

      response "404", "book or reader not found" do
        schema OpenapiSchemas.error("not_found")
        let(:body) { { card_number: "999999" } }

        run_test! { expect(error).to include("code" => "not_found", "message" => "Reader not found") }
      end

      response "409", "book already borrowed" do
        schema OpenapiSchemas.error("book_already_borrowed")
        before { create(:borrowing, book: book_record) }

        run_test! do
          expect(error).to include("code" => "book_already_borrowed", "details" => { "serial_number" => "004217" })
          expect(book_record.borrowings.count).to eq(1)
        end
      end
    end
  end

  path "/api/v1/books/{serial_number}/return" do
    parameter name: :serial_number, in: :path, schema: OpenapiSchemas::SIX_DIGITS

    post "Return a book" do
      tags "Borrowing"
      produces "application/json"

      response "200", "book returned" do
        schema OpenapiSchemas.data(OpenapiSchemas.ref("Borrowing"))
        before do
          travel_to(Time.zone.local(2026, 11, 1, 9, 0)) { create(:borrowing, book: book_record, reader: reader_record) }
          travel_to Time.zone.local(2026, 12, 2, 10, 15)
        end

        run_test! do
          expect(response.parsed_body["data"]).to include(
            "borrowed_at" => "2026-11-01T09:00:00.000+01:00",
            "returned_at" => "2026-12-02T10:15:00.000+01:00",
            "overdue" => false
          )
          expect(book_record).not_to be_borrowed
        end
      end

      response "404", "book not found" do
        schema OpenapiSchemas.error("not_found")
        let(:serial_number) { "999999" }

        run_test! { expect(error).to include("code" => "not_found", "message" => "Book not found") }
      end

      response "409", "book is not borrowed" do
        schema OpenapiSchemas.error("book_not_borrowed")

        run_test! { expect(error).to include("code" => "book_not_borrowed", "details" => { "serial_number" => "004217" }) }
      end
    end
  end

  describe "edge cases" do
    it "rejects a card number sent as a JSON number (leading zeros would be lost)" do
      post "/api/v1/books/#{serial_number}/borrow", params: { card_number: 4217 }, as: :json

      expect(response).to have_http_status(:bad_request)
      expect(error).to include("code" => "bad_request", "details" => { "param" => "card_number" })
    end

    it "returns 404 for an unknown book even with a valid reader" do
      post "/api/v1/books/999999/borrow", params: { card_number: reader_record.card_number }, as: :json

      expect(response).to have_http_status(:not_found)
      expect(error["message"]).to eq("Book not found")
    end

    it "lets a returned book be borrowed again, keeping the history" do
      post "/api/v1/books/#{serial_number}/borrow", params: { card_number: reader_record.card_number }, as: :json
      post "/api/v1/books/#{serial_number}/return"
      post "/api/v1/books/#{serial_number}/borrow", params: { card_number: create(:reader).card_number }, as: :json

      expect(response).to have_http_status(:created)
      expect(book_record.borrowings.count).to eq(2)
    end
  end
end
