# frozen_string_literal: true

# Base class for expected, client-facing domain errors.
# Subclasses declare an HTTP status and a stable machine-readable code;
# ApplicationController renders them in the uniform error envelope (docs/API.md).
class ApplicationError < StandardError
  class_attribute :status, instance_writer: false, default: :unprocessable_content
  class_attribute :code, instance_writer: false, default: "unprocessable"

  attr_reader :details

  def initialize(message = nil, details: {})
    super(message || code.humanize)
    @details = details
  end
end
