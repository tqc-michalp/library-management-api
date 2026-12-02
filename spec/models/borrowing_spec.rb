require "rails_helper"

RSpec.describe Borrowing do
  it "rejects a return before the borrow" do
    borrowing = build(:borrowing, returned_at: 1.day.ago)

    expect(errors_on(borrowing, :returned_at)).to include("can't be before borrowed_at")
  end

  it "rejects a due date not after the borrow" do
    borrowing = build(:borrowing, due_at: 1.minute.ago)

    expect(errors_on(borrowing, :due_at)).to include("must be after borrowed_at")
  end

  describe "#overdue?" do
    it "is true only for active borrowings past the due time" do
      borrowing = build(:borrowing, borrowed_at: 31.days.ago)

      expect(borrowing).to be_overdue
      expect(build(:borrowing, borrowed_at: 29.days.ago)).not_to be_overdue
      borrowing.returned_at = Time.current
      expect(borrowing).not_to be_overdue
    end
  end

  describe "database constraints" do
    it "rejects a second active borrowing for the same book but keeps history" do
      active = create(:borrowing)

      expect { create(:borrowing, :returned, book: active.book) }.not_to raise_error
      expect { create(:borrowing, book: active.book) }.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it "rejects a return before the borrow" do
      expect { build(:borrowing, returned_at: 1.day.ago).save(validate: false) }
        .to raise_error(ActiveRecord::StatementInvalid, /returned_not_before_borrowed/)
    end

    it "rejects a due date not after the borrow" do
      expect { build(:borrowing, due_at: 1.minute.ago).save(validate: false) }
        .to raise_error(ActiveRecord::StatementInvalid, /due_after_borrowed/)
    end
  end
end
