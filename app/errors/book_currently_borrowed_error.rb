# frozen_string_literal: true

class BookCurrentlyBorrowedError < ApplicationError
  self.status = :conflict
  self.code = "book_currently_borrowed"

  def initialize(serial_number)
    super("Book #{serial_number} is currently borrowed and cannot be deleted", details: { serial_number: })
  end
end
