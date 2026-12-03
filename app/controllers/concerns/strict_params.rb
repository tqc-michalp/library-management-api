# frozen_string_literal: true

# Input hygiene shared by every endpoint (docs/API.md, "Validation rules"):
# - NUL bytes are rejected anywhere in the path, query or body: PostgreSQL text cannot store them;
# - scalar inputs must be JSON strings, so `123456`, `true` or `{"a": 1}` are never coerced or silently dropped.
# Violations raise InvalidParameterError (400 bad_request with details.param).
module StrictParams
  extend ActiveSupport::Concern

  NULL_BYTE = "\u0000"

  included do
    before_action :reject_null_bytes
  end

  private

  def reject_null_bytes
    [ request.path_parameters, request.query_parameters, request.request_parameters ].each do |source|
      name = null_byte_param(source)
      raise InvalidParameterError.new(name.delete(NULL_BYTE), "must not contain null bytes") if name
    end
  end

  # Name of the innermost parameter whose key or value contains a NUL byte, or nil.
  def null_byte_param(value, name = nil)
    case value
    when String then name if value.include?(NULL_BYTE)
    when Array then value.lazy.filter_map { null_byte_param(it, name) }.first
    when Hash
      value.lazy.filter_map { |key, item| key.to_s.include?(NULL_BYTE) ? key.to_s : null_byte_param(item, key.to_s) }.first
    end
  end

  # Scalar parameter that must be a string when given; nil when absent unless required.
  def string_param(name, required: false)
    value = required ? params.expect(name) : params[name]
    return value if value.nil? || value.is_a?(String)

    raise InvalidParameterError.new(name, "must be a string")
  end

  # Like `params.expect(key => attributes)`, but rejects non-string attribute values
  # (expect drops objects/arrays, which would surface as a misleading "can't be blank").
  def expect_string_attributes(key, attributes)
    permitted = params.expect(key => attributes)
    attributes.each do |name|
      value = params[key][name]
      raise InvalidParameterError.new(name, "must be a string") unless value.nil? || value.is_a?(String)
    end
    permitted
  end
end
