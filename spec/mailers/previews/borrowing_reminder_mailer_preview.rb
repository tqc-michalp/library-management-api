# frozen_string_literal: true

# http://localhost:3000/rails/mailers/borrowing_reminder_mailer (development only)
class BorrowingReminderMailerPreview < ActionMailer::Preview
  def due_soon = BorrowingReminderMailer.with(borrowing: sample_borrowing(due_in_days: 3)).due_soon

  def due_today = BorrowingReminderMailer.with(borrowing: sample_borrowing(due_in_days: 0)).due_today

  private

  # Unsaved sample records: previews never touch the database.
  def sample_borrowing(due_in_days:)
    due_at = (Date.current + due_in_days).in_time_zone.change(hour: 11)
    Borrowing.new(
      book: Book.new(serial_number: "000001", title: "Solaris", author: "Stanisław Lem"),
      reader: Reader.new(card_number: "100001", name: "Anna Nowak", email: "anna.nowak@example.com"),
      borrowed_at: due_at - Borrowing::LOAN_PERIOD,
      due_at:
    )
  end
end
