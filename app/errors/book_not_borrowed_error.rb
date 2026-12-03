# frozen_string_literal: true

class BookNotBorrowedError < ApplicationError
  self.status = :conflict
  self.code = "book_not_borrowed"

  def initialize(serial_number)
    super("Book #{serial_number} is not borrowed", details: { serial_number: })
  end
end
