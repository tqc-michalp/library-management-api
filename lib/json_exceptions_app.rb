# frozen_string_literal: true

# `config.exceptions_app`: renders the uniform JSON error envelope (docs/API.md) for exceptions
# that escape controllers — unknown routes, malformed requests, unexpected errors.
# A plain Rack app on purpose: it must not parse the (possibly broken) request again.
# Puma's lowlevel_error_handler (config/puma.rb) uses `response` for requests rejected before they reach Rails.
class JsonExceptionsApp
  CODES = { 500 => "internal_error" }.freeze

  def self.call(env) = response(env["PATH_INFO"].to_s.delete_prefix("/").to_i)

  def self.response(status)
    status = 500 unless Rack::Utils::HTTP_STATUS_CODES.key?(status)
    code = CODES.fetch(status) { Rack::Utils::SYMBOL_TO_STATUS_CODE.key(status).to_s }
    body = { error: { code:, message: Rack::Utils::HTTP_STATUS_CODES.fetch(status), details: {} } }.to_json

    [ status, { "content-type" => "application/json; charset=utf-8" }, [ body ] ]
  end
end
