# frozen_string_literal: true

require "rails_helper"

RSpec.describe ReturnBook do
  it "closes the active borrowing" do
    borrowing = create(:borrowing, borrowed_at: 3.days.ago)
    freeze_time

    returned = described_class.call(book: borrowing.book)

    expect(returned).to eq(borrowing)
    expect(borrowing.reload.returned_at).to eq(Time.current)
    expect(borrowing.book).not_to be_borrowed
  end

  it "leaves the book it was given available, with no current borrowing cached" do
    book = create(:borrowing).book

    described_class.call(book:)

    expect(book.current_borrowing).to be_nil
    expect(BookSerializer.new(book).as_json[:status]).to eq("available")
  end

  it "reads the active borrowing under the lock, not a copy cached on the book" do
    book = create(:book)
    expect(book.current_borrowing).to be_nil # cached while the book was available
    borrowing = create(:borrowing, book: Book.find(book.id)) # lent meanwhile by another request

    expect(described_class.call(book:)).to eq(borrowing)
  end

  it "refuses a book that is not borrowed" do
    book = create(:book)
    create(:borrowing, :returned, book:)

    expect { described_class.call(book:) }.to raise_error(BookNotBorrowedError, /#{book.serial_number}/)
  end
end
