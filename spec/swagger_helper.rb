# frozen_string_literal: true

require "rails_helper"

# OpenAPI document generated from the request specs in spec/requests/api:
#   bin/rails rswag:specs:swaggerize  →  docs/openapi.yaml (served at /api-docs)
# Responses are validated against these schemas; undocumented properties fail the spec.
module OpenapiSchemas
  def self.ref(name) = { "$ref" => "#/components/schemas/#{name}" }
  def self.nullable(name) = { oneOf: [ ref(name), { type: "null" } ] }
  def self.object(properties) = { type: :object, properties:, required: properties.keys }

  SIX_DIGITS = { type: :string, pattern: "^[0-9]{6}$" }.freeze
  TIMESTAMP = { type: :string, format: "date-time" }.freeze

  BOOK_SUMMARY = {
    serial_number: SIX_DIGITS.merge(example: "004217"),
    title: { type: :string, example: "Solaris" },
    author: { type: :string, example: "Stanisław Lem" }
  }.freeze
  READER_SUMMARY = {
    card_number: SIX_DIGITS.merge(example: "000123"),
    name: { type: :string, example: "Anna Nowak" },
    email: { type: :string, format: :email, example: "anna@example.com" }
  }.freeze
  # Input rules (docs/API.md, "Validation rules"); length limits apply after whitespace normalization.
  TEXT_INPUT = { type: :string, minLength: 1, maxLength: ApplicationRecord::MAX_TEXT_LENGTH, description: "Whitespace is squished" }.freeze
  BOOK_INPUT = BOOK_SUMMARY.merge(
    title: TEXT_INPUT.merge(example: "Solaris"),
    author: TEXT_INPUT.merge(example: "Stanisław Lem")
  ).freeze
  READER_INPUT = READER_SUMMARY.merge(
    name: TEXT_INPUT.merge(example: "Anna Nowak"),
    email: TEXT_INPUT.merge(format: :email, description: "Stripped and lower-cased", example: "anna@example.com")
  ).freeze
  BORROWING_TIMES = {
    borrowed_at: TIMESTAMP,
    due_at: TIMESTAMP.merge(description: "borrowed_at + 30 days"),
    returned_at: { type: %w[string null], format: "date-time", description: "null while the book is on loan" },
    overdue: { type: :boolean, description: "Active and past the due date (the calendar day of due_at, Europe/Warsaw)" }
  }.freeze
  BOOK = BOOK_SUMMARY.merge(
    status: { type: :string, enum: %w[available borrowed] },
    current_borrowing: nullable("BookBorrowing")
  ).freeze

  ALL = {
    Book: object(BOOK),
    BookWithHistory: object(BOOK.merge(borrowings: { type: :array, items: ref("BookBorrowing"), description: "Newest first" })),
    BookInput: { type: :object, properties: BOOK_INPUT, required: BOOK_INPUT.keys },
    Reader: object(READER_SUMMARY),
    ReaderWithActiveBorrowings: object(READER_SUMMARY.merge(active_borrowings: { type: :array, items: ref("ReaderBorrowing") })),
    ReaderInput: { type: :object, properties: READER_INPUT, required: READER_INPUT.keys },
    Borrowing: object({ book: object(BOOK_SUMMARY), reader: object(READER_SUMMARY) }.merge(BORROWING_TIMES)),
    BookBorrowing: object({ reader: object(READER_SUMMARY) }.merge(BORROWING_TIMES)),
    ReaderBorrowing: object({ book: object(BOOK_SUMMARY) }.merge(BORROWING_TIMES)),
    PaginationMeta: object(
      page: { type: :integer, minimum: 1 },
      per_page: { type: :integer, minimum: 1, maximum: 100 },
      total_count: { type: :integer, minimum: 0 },
      total_pages: { type: :integer, minimum: 0 }
    )
  }.freeze

  def self.data(schema) = object(data: schema)
  def self.list(name) = object(data: { type: :array, items: ref(name) }, meta: ref("PaginationMeta"))

  # Error envelope listing the codes a given response can carry (docs/API.md, "Errors").
  def self.error(*codes)
    object(error: object(code: { type: :string, enum: codes }, message: { type: :string }, details: { type: :object, additionalProperties: true }))
  end
end

RSpec.configure do |config|
  config.openapi_root = Rails.root.join("docs").to_s
  config.openapi_format = :yaml
  config.openapi_no_additional_properties = true

  config.openapi_specs = {
    "openapi.yaml" => {
      openapi: "3.1.0",
      info: {
        title: "Library Management API",
        version: "v1",
        description: "JSON API for library staff. Human-readable contract, validation rules and error codes: " \
                     "docs/API.md. Any endpoint answers 400 bad_request to a NUL byte in the path, query or body."
      },
      servers: [ { url: "http://localhost:3000" } ],
      paths: {},
      components: { schemas: OpenapiSchemas::ALL }
    }
  }
end
