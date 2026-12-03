# frozen_string_literal: true

# Central mapping of expected exceptions to the uniform error envelope:
#   { "error": { "code": "snake_case", "message": "...", "details": {} } }
# Anything else propagates to JsonExceptionsApp (500 internal_error, reported via Rails.error).
class ApplicationController < ActionController::API
  include StrictParams

  # Unique indexes backing a uniqueness validation. Violating one means a concurrent request won the race after
  # validation passed, so it is reported exactly like the validation would have: 422 with the field.
  UNIQUE_INDEX_FIELDS = {
    "index_books_on_serial_number" => :serial_number,
    "index_readers_on_card_number" => :card_number,
    "index_readers_on_email" => :email
  }.freeze

  rescue_from ActiveRecord::RecordNotUnique do |error|
    field = UNIQUE_INDEX_FIELDS[unique_constraint_name(error)]
    raise error unless field # any other duplicate is a bug: 500, reported via Rails.error

    render_error :unprocessable_content, "validation_failed", "Validation failed", { field => [ "has already been taken" ] }
  end

  rescue_from ActionController::ParameterMissing do |error|
    render_error :bad_request, "bad_request", "Missing or invalid parameter: #{error.param}", { param: error.param }
  end

  rescue_from ActionDispatch::Http::Parameters::ParseError do
    render_error :bad_request, "bad_request", "Malformed request body"
  end

  rescue_from ActiveRecord::RecordNotFound do |error|
    render_error :not_found, "not_found", "#{error.model || 'Resource'} not found"
  end

  rescue_from ActiveRecord::RecordInvalid do |error|
    render_error :unprocessable_content, "validation_failed", "Validation failed", error.record.errors.to_hash
  end

  rescue_from ApplicationError do |error|
    render_error error.status, error.code, error.message, error.details
  end

  private

  def unique_constraint_name(error)
    error.cause.result&.error_field(PG::PG_DIAG_CONSTRAINT_NAME) if error.cause.respond_to?(:result)
  end

  def render_error(status, code, message, details = {})
    render json: { error: { code:, message:, details: } }, status:
  end
end
