# frozen_string_literal: true

module ModelHelpers
  # Validates the record and returns the error messages for one attribute.
  def errors_on(record, attribute)
    record.validate
    record.errors[attribute]
  end
end

RSpec.configure { |config| config.include ModelHelpers, type: :model }
