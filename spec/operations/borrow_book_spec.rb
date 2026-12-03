# frozen_string_literal: true

require "rails_helper"

RSpec.describe BorrowBook do
  let(:book) { create(:book) }
  let(:reader) { create(:reader) }

  it "creates an active borrowing due after the loan period" do
    freeze_time

    borrowing = described_class.call(book:, reader:)

    expect(borrowing).to be_persisted
    expect(borrowing).to have_attributes(book:, reader:, borrowed_at: Time.current, due_at: 30.days.from_now, returned_at: nil)
  end

  it "keeps the wall-clock time across a DST change in the library time zone" do
    travel_to Time.zone.local(2026, 3, 15, 10, 0)

    expect(described_class.call(book:, reader:).due_at).to eq(Time.zone.local(2026, 4, 14, 10, 0))
  end

  it "refuses a book that is already borrowed" do
    create(:borrowing, book:)

    expect { described_class.call(book:, reader:) }.to raise_error(BookAlreadyBorrowedError, /#{book.serial_number}/)
  end

  it "maps a lost race on the active-borrowing index to BookAlreadyBorrowedError" do
    create(:borrowing, book:)
    allow(book).to receive(:borrowed?).and_return(false) # simulate a check that missed a concurrent insert

    expect { described_class.call(book:, reader:) }.to raise_error(BookAlreadyBorrowedError)
  end

  context "with concurrent requests for the same book" do
    self.use_transactional_tests = false

    after do
      Borrowing.delete_all
      Book.delete_all
      Reader.delete_all
    end

    it "lets exactly one of them borrow it" do
      book = create(:book)
      readers = create_list(:reader, 4)
      start = Concurrent::CountDownLatch.new(1)

      threads = readers.map do |reader|
        Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do
            start.wait
            described_class.call(book: Book.find(book.id), reader:)
            :borrowed
          rescue BookAlreadyBorrowedError
            :rejected
          end
        end
      end
      start.count_down

      expect(threads.map(&:value).tally).to eq(borrowed: 1, rejected: 3)
      expect(book.borrowings.active.count).to eq(1)
    end
  end
end
