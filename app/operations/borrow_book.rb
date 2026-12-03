# frozen_string_literal: true

# Lends a book to a reader for Borrowing::LOAN_PERIOD.
# Serialized per book by a row lock; the partial unique index on active borrowings is the backstop.
class BorrowBook
  def self.call(...) = new(...).call

  def initialize(book:, reader:, now: Time.current)
    @book = book
    @reader = reader
    @now = now
  end

  def call
    @book.with_lock do
      raise BookAlreadyBorrowedError.new(@book.serial_number) if @book.borrowed?

      @book.borrowings.create!(reader: @reader, borrowed_at: @now, due_at: @now + Borrowing::LOAN_PERIOD)
    end
  rescue ActiveRecord::RecordNotUnique
    raise BookAlreadyBorrowedError.new(@book.serial_number)
  end
end
