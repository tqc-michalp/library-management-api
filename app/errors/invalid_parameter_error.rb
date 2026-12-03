# frozen_string_literal: true

class InvalidParameterError < ApplicationError
  self.status = :bad_request
  self.code = "bad_request"

  def initialize(param, message)
    super("Invalid parameter #{param}: #{message}", details: { param: param.to_s })
  end
end
