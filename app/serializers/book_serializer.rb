# frozen_string_literal: true

# Book representation (docs/API.md). Expects `current_borrowing: :reader` to be preloaded or,
# with `history: true`, `borrowings: :reader` (the current borrowing is then taken from the history).
class BookSerializer
  def self.summary(book)
    { serial_number: book.serial_number, title: book.title, author: book.author }
  end

  def initialize(book, history: false)
    @book = book
    @history = history
  end

  def as_json(*)
    current = current_borrowing
    json = self.class.summary(@book).merge(
      status: current ? "borrowed" : "available",
      current_borrowing: current && BorrowingSerializer.new(current, book: false).as_json
    )
    json[:borrowings] = history.map { BorrowingSerializer.new(it, book: false).as_json } if @history
    json
  end

  private

  # The loaded history already contains the active borrowing (at most one per book), so it saves a query.
  def current_borrowing = @history ? @book.borrowings.find(&:active?) : @book.current_borrowing

  def history = @book.borrowings.sort_by { [ it.borrowed_at, it.id ] }.reverse
end
