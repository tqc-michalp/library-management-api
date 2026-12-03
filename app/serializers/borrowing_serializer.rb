# frozen_string_literal: true

# Borrowing representation (docs/API.md). The parent resource is omitted when nested.
class BorrowingSerializer
  def initialize(borrowing, book: true, reader: true)
    @borrowing = borrowing
    @book = book
    @reader = reader
  end

  def as_json(*)
    json = {}
    json[:book] = BookSerializer.summary(@borrowing.book) if @book
    json[:reader] = ReaderSerializer.summary(@borrowing.reader) if @reader
    json.merge(
      borrowed_at: @borrowing.borrowed_at,
      due_at: @borrowing.due_at,
      returned_at: @borrowing.returned_at,
      overdue: @borrowing.overdue?
    )
  end
end
