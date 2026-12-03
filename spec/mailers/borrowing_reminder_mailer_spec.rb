# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("spec/mailers/previews/borrowing_reminder_mailer_preview")

RSpec.describe BorrowingReminderMailer do
  let(:reader) { create(:reader, name: "Anna Nowak", email: "anna@example.com", card_number: "100001") }
  let(:book) { create(:book, serial_number: "000042", title: "Solaris", author: "Stanisław Lem") }
  let(:borrowing) { create(:borrowing, book:, reader:, borrowed_at: Time.zone.local(2026, 11, 5, 11, 0)) }

  before { travel_to Time.zone.local(2026, 12, 2, 8, 0) }

  def bodies(mail) = [ mail.text_part.decoded, mail.html_part.decoded ]

  describe "#due_soon" do
    subject(:mail) { described_class.with(borrowing:).due_soon }

    it "tells the reader when the book is due, in text and HTML" do
      expect(mail.to).to eq([ "anna@example.com" ])
      expect(mail[:to].to_s).to eq("Anna Nowak <anna@example.com>")
      expect(mail[:from].to_s).to eq("City Library <library@example.com>")
      expect(mail.subject).to eq('Reminder: "Solaris" is due on December 5, 2026')
      bodies(mail).each do |body|
        expect(body).to include("Anna Nowak", "Solaris", "Stanisław Lem", "000042", "December 5, 2026", "3 days", "100001")
      end
    end
  end

  it "logs the delivery by borrowing and card number, without the email address" do
    logged = []
    allow(ActionMailer::Base.logger).to receive(:info).and_wrap_original do |original, *args, &block|
      logged << args.first
      original.call(*args, &block)
    end

    described_class.with(borrowing:).due_soon.deliver_now

    expect(logged).to include("BorrowingReminderMailer#due_soon (borrowing #{borrowing.id}, card 100001): handed to :test delivery")
    expect(logged.join).not_to include("anna@example.com")
  end

  describe "#due_today" do
    subject(:mail) { described_class.with(borrowing:).due_today }

    before { travel_to Time.zone.local(2026, 12, 5, 8, 0) }

    it "tells the reader the book is due today" do
      expect(mail.subject).to eq('"Solaris" is due today')
      bodies(mail).each { |body| expect(body).to include("due today", "December 5, 2026") }
    end
  end

  it "sends nothing when the book was returned after the reminder was queued" do
    borrowing.update!(returned_at: Time.current)

    expect(described_class.with(borrowing:).due_today.message).to be_a(ActionMailer::Base::NullMail)
  end

  context "when the borrowing is gone before the queued reminder is delivered" do
    before { described_class.with(borrowing:).due_today.deliver_later }

    it "sends nothing and does not fail: the book was returned, then deleted with its history" do
      ReturnBook.call(book:)
      book.destroy_unless_borrowed!

      expect { perform_enqueued_jobs }.not_to raise_error
      expect(ActionMailer::Base.deliveries).to be_empty
    end

    it "still fails when the borrowing cannot be loaded for another reason" do
      allow(GlobalID::Locator).to receive(:locate).and_raise(ActiveRecord::ConnectionNotEstablished)

      expect { perform_enqueued_jobs }.to raise_error(ActiveJob::DeserializationError)
    end
  end

  it "renders the previews" do
    preview = BorrowingReminderMailerPreview.new

    expect(preview.due_soon.subject).to include("is due on")
    expect(preview.due_today.subject).to include("is due today")
  end
end
