# Central mapping of expected exceptions to the uniform error envelope:
#   { "error": { "code": "snake_case", "message": "...", "details": {} } }
# Anything else propagates to JsonExceptionsApp (500 internal_error, reported via Rails.error).
class ApplicationController < ActionController::API
  rescue_from ActiveRecord::RecordNotUnique do
    render_error :conflict, "conflict", "Request conflicts with the current state of the resource"
  end

  rescue_from ActionController::ParameterMissing do |error|
    render_error :bad_request, "bad_request", "Missing or invalid parameter: #{error.param}", { param: error.param }
  end

  rescue_from ActionDispatch::Http::Parameters::ParseError do
    render_error :bad_request, "bad_request", "Malformed request body"
  end

  rescue_from ActionDispatch::Http::MimeNegotiation::InvalidType do
    render_error :bad_request, "bad_request", "Invalid Content-Type header"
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

  def render_error(status, code, message, details = {})
    render json: { error: { code:, message:, details: } }, status:
  end
end
