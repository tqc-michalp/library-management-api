namespace :reminders do
  desc "Send due-date reminders now (same as the daily recurring task; already-sent reminders are skipped)"
  task send: :environment do
    SendDueDateRemindersJob.perform_now
  end
end
