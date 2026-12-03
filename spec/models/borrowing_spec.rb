# frozen_string_literal: true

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
    let(:borrowing) { build(:borrowing, borrowed_at: Time.zone.local(2026, 1, 10, 11, 0)) } # due 2026-02-09 11:00

    it "is false through the whole due date and true from the next day (library time zone)" do
      travel_to(Time.zone.local(2026, 2, 9, 23, 59)) { expect(borrowing).not_to be_overdue }
      travel_to(Time.zone.local(2026, 2, 10, 0, 0)) { expect(borrowing).to be_overdue }
    end

    it "uses the library date of due_at, not the UTC one" do
      borrowing = build(:borrowing, borrowed_at: Time.zone.local(2026, 1, 10, 0, 30)) # due 2026-02-09 00:30 CET = 02-08 UTC

      travel_to(Time.zone.local(2026, 2, 9, 12, 0)) { expect(borrowing).not_to be_overdue }
    end

    it "is false once returned" do
      borrowing.returned_at = Time.zone.local(2026, 2, 1)

      travel_to(Time.zone.local(2026, 3, 1)) { expect(borrowing).not_to be_overdue }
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
