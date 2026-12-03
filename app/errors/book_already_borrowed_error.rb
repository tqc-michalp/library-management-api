# frozen_string_literal: true

class BookAlreadyBorrowedError < ApplicationError
  self.status = :conflict
  self.code = "book_already_borrowed"

  def initialize(serial_number)
    super("Book #{serial_number} is already borrowed", details: { serial_number: })
  end
end
