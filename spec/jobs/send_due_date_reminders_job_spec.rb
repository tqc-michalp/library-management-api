# frozen_string_literal: true

require "rails_helper"
require "fugit"

RSpec.describe SendDueDateRemindersJob do
  # Library time: 2026-12-02 07:59 Europe/Warsaw (UTC+1), just before the daily run.
  let(:now) { Time.zone.local(2026, 12, 2, 7, 59) }

  before { travel_to now }

  def loan_due(time, **attributes)
    create(:borrowing, borrowed_at: time - Borrowing::LOAN_PERIOD, due_at: time, **attributes)
  end

  def enqueued_reminders
    enqueued_jobs.select { it["job_class"] == "ActionMailer::MailDeliveryJob" }
      .map { |job| job["arguments"].values_at(1, 3).then { |action, params| [ action, GlobalID::Locator.locate(params["params"]["borrowing"]["_aj_globalid"]) ] } }
  end

  it "reminds about loans due today and within the next three days" do
    today = loan_due(Time.zone.local(2026, 12, 2, 18, 0))
    in_three_days = loan_due(Time.zone.local(2026, 12, 5, 11, 0))
    in_one_day = loan_due(Time.zone.local(2026, 12, 3, 11, 0)) # e.g. yesterday's run was missed: catch-up
    loan_due(Time.zone.local(2026, 12, 6, 0, 0))               # four days away: not yet
    loan_due(Time.zone.local(2026, 12, 1, 23, 59))             # overdue: no reminder
    loan_due(Time.zone.local(2026, 12, 4, 11, 0), returned_at: Time.zone.local(2026, 12, 1, 10, 0))

    described_class.perform_now

    expect(enqueued_reminders).to contain_exactly(
      [ "due_today", today ], [ "due_soon", in_three_days ], [ "due_soon", in_one_day ]
    )
    expect(today.reload.due_today_reminder_sent_at).to eq(now)
    expect(in_three_days.reload.due_soon_reminder_sent_at).to eq(now)
  end

  it "decides by the due date in the library time zone, not UTC" do
    # 2026-12-05 00:30 in Warsaw is still 2026-12-04 in UTC.
    loan = loan_due(Time.zone.local(2026, 12, 5, 0, 30))
    late_in_window = loan_due(Time.zone.local(2026, 12, 5, 23, 59))

    described_class.perform_now

    expect(enqueued_reminders.map(&:last)).to contain_exactly(loan, late_in_window)
  end

  it "never sends the same reminder twice" do
    loan_due(Time.zone.local(2026, 12, 5, 11, 0))
    loan_due(Time.zone.local(2026, 12, 2, 11, 0))

    described_class.perform_now
    travel 1.hour
    described_class.perform_now
    travel 1.day # the due_soon loan is now 2 days away; already reminded
    described_class.perform_now

    expect(enqueued_reminders.map(&:first)).to contain_exactly("due_soon", "due_today")
  end

  it "sends due_today even when due_soon was sent earlier" do
    loan = loan_due(Time.zone.local(2026, 12, 2, 11, 0), due_soon_reminder_sent_at: 3.days.ago)

    described_class.perform_now

    expect(enqueued_reminders).to eq([ [ "due_today", loan ] ])
  end

  it "lets only the first claim of a reminder win, even from a stale selection" do
    loan = loan_due(Time.zone.local(2026, 12, 5, 11, 0)) # in-memory copy keeps sent_at = nil
    job = described_class.new

    expect(job.send(:claim, loan, :due_soon_reminder_sent_at)).to be(true)
    expect(job.send(:claim, loan, :due_soon_reminder_sent_at)).to be(false)
  end

  context "with concurrent workers" do
    self.use_transactional_tests = false

    after do
      Borrowing.delete_all
      Book.delete_all
      Reader.delete_all
    end

    it "claims each reminder exactly once" do
      loans = [ 2, 3, 4, 5 ].map { |day| loan_due(Time.zone.local(2026, 12, day, 11, 0)) }
      start = Concurrent::CountDownLatch.new(1)

      threads = Array.new(3) do
        Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do
            start.wait
            described_class.perform_now
          end
        end
      end
      start.count_down
      threads.each(&:join)

      expect(enqueued_reminders.map(&:last)).to match_array(loans)
    end
  end

  it "releases the claim when the email cannot be enqueued, so the next run retries it" do
    loan = loan_due(Time.zone.local(2026, 12, 2, 18, 0))
    delivery = instance_double(ActionMailer::MessageDelivery)
    allow(delivery).to receive(:deliver_later).and_raise(ActiveRecord::ConnectionNotEstablished, "queue database down")
    allow(BorrowingReminderMailer).to receive(:with).and_return(double(due_today: delivery))

    expect { described_class.perform_now }.to raise_error(ActiveRecord::ConnectionNotEstablished)
    expect(loan.reload.due_today_reminder_sent_at).to be_nil

    allow(BorrowingReminderMailer).to receive(:with).and_call_original
    described_class.perform_now

    expect(enqueued_reminders).to eq([ [ "due_today", loan ] ])
    expect(loan.reload.due_today_reminder_sent_at).to eq(now)
  end

  it "is scheduled hourly from 08:00 to 20:00 library time, so a missed run is retried the same day" do
    task = Rails.application.config_for(:recurring, env: "production").fetch(:send_due_date_reminders)
    cron = Fugit.parse_cron(task[:schedule])
    runs = Enumerator.produce(cron.next_time(Time.zone.local(2026, 12, 2, 0, 30)).to_t) { cron.next_time(it).to_t }

    expect(task[:class].constantize).to eq(described_class)
    expect(runs.take(14).map { it.in_time_zone.strftime("%d %H:%M") }).to eq(
      (8..20).map { format("02 %02d:00", it) } + [ "03 08:00" ]
    )
  end
end
