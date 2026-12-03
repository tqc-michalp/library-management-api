# frozen_string_literal: true

require "rails_helper"

RSpec.describe Reader do
  describe "validations" do
    it "requires a six-digit card number" do
      expect(build(:reader, card_number: "000001")).to be_valid
      expect(errors_on(build(:reader, card_number: "1234"), :card_number)).to include("must be exactly six digits")
    end

    it "requires a unique card number" do
      create(:reader, card_number: "123456")

      expect(errors_on(build(:reader, card_number: "123456"), :card_number)).to include("has already been taken")
    end

    it "requires a name and a well-formed email" do
      reader = build(:reader, name: "", email: "not-an-email")

      expect(reader).not_to be_valid
      expect(reader.errors.attribute_names).to contain_exactly(:name, :email)
    end

    it "treats a name made only of invisible format characters as blank" do
      expect(errors_on(build(:reader, name: "\u200B\u200B"), :name)).to include("can't be blank")
    end

    it "normalizes email and treats it as case-insensitively unique" do
      create(:reader, email: "anna@example.com")
      reader = build(:reader, email: "  ANNA@Example.com ")

      expect(reader.email).to eq("anna@example.com")
      expect(errors_on(reader, :email)).to include("has already been taken")
    end
  end

  describe "database constraints" do
    it_behaves_like "a checked text column", :name
    it_behaves_like "a checked text column", :email, value: ->(length) { "#{'a' * (length - 12)}@example.com" }

    it "rejects a malformed card number" do
      expect { build(:reader, card_number: "abc123").save(validate: false) }.to raise_error(ActiveRecord::StatementInvalid, /card_number_six_digits/)
    end

    it "rejects an email differing only in case" do
      create(:reader, email: "anna@example.com")
      other = create(:reader)

      expect { other.update_column(:email, "ANNA@example.com") }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  it "lists active borrowings by due date" do
    reader = create(:reader)
    later = create(:borrowing, reader:, borrowed_at: 1.day.ago)
    sooner = create(:borrowing, reader:, borrowed_at: 5.days.ago)
    create(:borrowing, :returned, reader:)

    expect(reader.active_borrowings).to eq([ sooner, later ])
  end
end
