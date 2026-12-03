# frozen_string_literal: true

# Runs hourly during the day (config/recurring.yml) and emails readers about loans due soon and due today.
# Each reminder is claimed atomically before its email is enqueued, so reruns and concurrent
# workers never send it twice (at-most-once delivery; docs/DECISIONS.md ADR 10 and 21).
class SendDueDateRemindersJob < ApplicationJob
  queue_as :default

  # Reminder kind => days from today on which a loan's due date must fall.
  # due_soon spans the whole window so even a lost day still reminds the reader (catch-up);
  # due_today has no catch-up after its day: the loan is overdue by then (ADR 21).
  WINDOWS = { due_soon: 1..3, due_today: 0..0 }.freeze

  def perform
    today = Date.current
    sent = WINDOWS.to_h do |kind, days|
      [ kind, remind(kind, (today + days.begin)..(today + days.end)) ]
    end
    logger.info "Due-date reminders for #{today}: #{sent.map { |kind, count| "#{count} #{kind}" }.join(', ')}"
  end

  private

  def remind(kind, due_days)
    column = :"#{kind}_reminder_sent_at"
    Borrowing.active.where(column => nil).due_on(due_days).find_each.count do |borrowing|
      next false unless claim(borrowing, column)

      enqueue(kind, borrowing, column)
      true
    end
  end

  # rubocop:disable Rails/SkipsModelValidations -- claims are single-statement conditional UPDATEs (ADR 10)

  # Conditional UPDATE: only one caller can flip the column from NULL.
  def claim(borrowing, column)
    now = Time.current
    Borrowing.active.where(id: borrowing.id, column => nil).update_all(column => now, updated_at: now) == 1
  end

  # If the email cannot be enqueued (e.g. the queue database is down), release the claim so the next run retries it,
  # then fail the job so the error is visible.
  def enqueue(kind, borrowing, column)
    BorrowingReminderMailer.with(borrowing:).public_send(kind).deliver_later
  rescue StandardError
    Borrowing.where(id: borrowing.id).update_all(column => nil)
    raise
  end
  # rubocop:enable Rails/SkipsModelValidations
end
