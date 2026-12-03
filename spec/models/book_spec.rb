# frozen_string_literal: true

require "rails_helper"

RSpec.describe Book do
  describe "validations" do
    it "accepts a six-digit serial number with leading zeros" do
      expect(build(:book, serial_number: "000042")).to be_valid
    end

    it "rejects serial numbers that are not exactly six digits" do
      %w[12345 1234567 12a456].push(" 123456").each do |serial_number|
        book = build(:book, serial_number:)
        expect(book).not_to be_valid, serial_number
        expect(book.errors[:serial_number]).to include("must be exactly six digits")
      end
    end

    it "requires a unique serial number" do
      create(:book, serial_number: "123456")

      expect(errors_on(build(:book, serial_number: "123456"), :serial_number)).to include("has already been taken")
    end

    it "requires title and author" do
      book = build(:book, title: " ", author: nil)

      expect(book).not_to be_valid
      expect(book.errors.attribute_names).to contain_exactly(:title, :author)
    end

    it "squishes title and author" do
      expect(build(:book, title: "  The   Cyberiad ", author: " Lem ")).to have_attributes(title: "The Cyberiad", author: "Lem")
    end

    it "treats a title or author made only of invisible format characters as blank" do
      [ "\u200B", "\u200B \u2060", "\uFEFF\u200D", " \u00AD " ].each do |invisible|
        book = build(:book, title: invisible, author: invisible)

        expect(book).to have_attributes(title: "", author: ""), invisible.dump
        expect(errors_on(book, :title)).to include("can't be blank"), invisible.dump
      end
    end

    it "keeps format characters that are part of visible text" do
      [
        "Zażółć gęślą jaźń",          # Polish letters
        "Family 👨\u200D👩\u200D👧",    # emoji ZWJ sequence
        "می\u200Cخواهم",               # ZWNJ inside a Persian word
        "Flag 🏴\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}" # tag sequence (Scotland)
      ].each do |title|
        expect(build(:book, title:)).to have_attributes(title:).and be_valid
      end
    end
  end

  describe "database constraints" do
    it_behaves_like "a checked text column", :title
    it_behaves_like "a checked text column", :author

    it "rejects a malformed serial number" do
      expect { build(:book, serial_number: "12345").save(validate: false) }.to raise_error(ActiveRecord::StatementInvalid, /serial_number_six_digits/)
    end

    it "rejects a duplicate serial number" do
      create(:book, serial_number: "123456")

      expect { build(:book, serial_number: "123456").save(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  describe "status scopes" do
    it "splits books into available and borrowed by active borrowings" do
      available = create(:book)
      borrowed = create(:book)
      returned = create(:book)
      create(:borrowing, book: borrowed)
      create(:borrowing, :returned, book: returned)

      expect(described_class.available).to contain_exactly(available, returned)
      expect(described_class.borrowed).to contain_exactly(borrowed)
    end
  end

  describe ".search" do
    it "matches title or author case-insensitively and treats wildcards literally" do
      solaris = create(:book, title: "Solaris", author: "Stanisław Lem")
      create(:book, title: "Quo Vadis", author: "Henryk Sienkiewicz")
      percent = create(:book, title: "100% Lem", author: "Someone")

      expect(described_class.search("sol")).to contain_exactly(solaris)
      expect(described_class.search("LEM")).to contain_exactly(solaris, percent)
      expect(described_class.search("%")).to contain_exactly(percent)
    end

    it "can be answered from the trigram indexes on title and author" do
      # A tiny test table is cheaper to scan, so make the planner show whether the indexes apply at all.
      described_class.connection.execute("SET LOCAL enable_seqscan = off")

      plan = described_class.search("lem").explain.inspect

      expect(plan).to include("index_books_on_title_trigram", "index_books_on_author_trigram")
    end
  end

  describe "#history" do
    it "lists every borrowing newest first, the later id first on equal times" do
      book = create(:book)
      at = 2.months.ago
      oldest = create(:borrowing, :returned, book:, borrowed_at: at)
      tie_first = create(:borrowing, :returned, book:, borrowed_at: at + 10.days)
      tie_second = create(:borrowing, :returned, book:, borrowed_at: at + 10.days)
      newest = create(:borrowing, book:)

      expect(book.history).to eq([ newest, tie_second, tie_first, oldest ])
    end
  end

  describe "#active_borrowing and #status" do
    it "are the active borrowing and borrowed while one exists" do
      book = create(:book)
      create(:borrowing, :returned, book:, borrowed_at: 1.month.ago)
      active = create(:borrowing, book:)

      expect(described_class.find(book.id)).to have_attributes(active_borrowing: active, status: "borrowed")
    end

    it "are nil and available without an active borrowing" do
      book = create(:borrowing, :returned).book

      expect(described_class.find(book.id)).to have_attributes(active_borrowing: nil, status: "available")
    end

    it "take the active borrowing from a loaded history without another query" do
      active = create(:borrowing)
      book = described_class.preload(:history).find(active.book_id)

      expect(count_queries { expect(book.active_borrowing).to eq(active) }).to eq(0)
    end
  end

  describe "#destroy_unless_borrowed!" do
    it "deletes the book together with its borrowing history" do
      book = create(:book)
      create(:borrowing, :returned, book:)

      expect { book.destroy_unless_borrowed! }.to change(described_class, :count).by(-1).and change(Borrowing, :count).by(-1)
    end

    it "refuses while the book is borrowed" do
      book = create(:borrowing).book

      expect { book.destroy_unless_borrowed! }.to raise_error(BookCurrentlyBorrowedError)
      expect(book.reload).to be_persisted
    end
  end
end
