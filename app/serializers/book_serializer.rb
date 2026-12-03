# frozen_string_literal: true

# Book representation (docs/API.md). Expects `current_borrowing: :reader` to be preloaded or, with `history: true`,
# `history: :reader`.
class BookSerializer
  def self.summary(book)
    { serial_number: book.serial_number, title: book.title, author: book.author }
  end

  def initialize(book, history: false)
    @book = book
    @history = history
  end

  def as_json(*)
    current = @book.active_borrowing
    json = self.class.summary(@book).merge(
      status: @book.status,
      current_borrowing: current && BorrowingSerializer.new(current, book: false).as_json
    )
    json[:borrowings] = @book.history.map { BorrowingSerializer.new(it, book: false).as_json } if @history
    json
  end
end
