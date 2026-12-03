# frozen_string_literal: true

class BorrowingReminderMailer < ApplicationMailer
  # The delivery job could not load the borrowing: it was deleted with its book after the reminder was queued.
  # A borrowed book cannot be deleted, so it was returned first: send nothing, as #reminder does for a returned book.
  # Any other failure (e.g. the database is down) still fails the job.
  rescue_from ActiveJob::DeserializationError do |error|
    raise error unless error.cause.is_a?(ActiveRecord::RecordNotFound)

    logger.info "BorrowingReminderMailer: borrowing no longer exists, reminder not sent"
  end

  before_action do
    @borrowing = params.fetch(:borrowing)
    @book = @borrowing.book
    @reader = @borrowing.reader
    @due_date = @borrowing.due_at.to_date
  end

  def due_soon
    @days_left = (@due_date - Date.current).to_i
    reminder "Reminder: \"#{@book.title}\" is due on #{l(@due_date, format: :long)}"
  end

  def due_today
    reminder "\"#{@book.title}\" is due today"
  end

  private

  def log_reference = "borrowing #{@borrowing.id}, card #{@reader.card_number}"

  def reminder(subject)
    return unless @borrowing.active? # returned after the reminder was queued: send nothing

    mail to: email_address_with_name(@reader.email, @reader.name), subject:
  end
end
