# Closes the book's active borrowing.
class ReturnBook
  def self.call(...) = new(...).call

  def initialize(book:, now: Time.current)
    @book = book
    @now = now
  end

  def call
    @book.with_lock do # reloads the book, so current_borrowing is read under the lock
      borrowing = @book.current_borrowing
      raise BookNotBorrowedError.new(@book.serial_number) unless borrowing

      borrowing.update!(returned_at: @now)
      borrowing
    end
  end
end
