# frozen_string_literal: true

# Closes the book's active borrowing.
class ReturnBook
  def self.call(...) = new(...).call

  def initialize(book:, now: Time.current)
    @book = book
    @now = now
  end

  def call
    @book.with_lock do
      borrowing = @book.borrowings.active.first
      raise BookNotBorrowedError.new(@book.serial_number) unless borrowing

      borrowing.update!(returned_at: @now)
      borrowing
    end
  end
end
