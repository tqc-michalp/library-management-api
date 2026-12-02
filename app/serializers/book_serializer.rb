# Book representation (docs/API.md). Expects `current_borrowing: :reader` to be preloaded
# and, with `history: true`, also `borrowings: :reader`.
class BookSerializer
  def self.summary(book)
    { serial_number: book.serial_number, title: book.title, author: book.author }
  end

  def initialize(book, history: false)
    @book = book
    @history = history
  end

  def as_json(*)
    current = @book.current_borrowing
    json = self.class.summary(@book).merge(
      status: current ? "borrowed" : "available",
      current_borrowing: current && BorrowingSerializer.new(current, book: false).as_json
    )
    json[:borrowings] = history.map { BorrowingSerializer.new(it, book: false).as_json } if @history
    json
  end

  private

  def history = @book.borrowings.sort_by { [ it.borrowed_at, it.id ] }.reverse
end
