# frozen_string_literal: true

class AddReminderTrackingToBorrowings < ActiveRecord::Migration[8.1]
  def change
    # Set atomically when a reminder is claimed for sending; NULL = not sent yet.
    add_column :borrowings, :due_soon_reminder_sent_at, :datetime
    add_column :borrowings, :due_today_reminder_sent_at, :datetime

    # Reminder lookup: active borrowings by due date.
    add_index :borrowings, :due_at, where: "returned_at IS NULL", name: "index_borrowings_on_due_at_active"
  end
end
