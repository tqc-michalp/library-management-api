# frozen_string_literal: true

require "rails_helper"
require "rake"

RSpec.describe "rake reminders:send" do
  before(:all) { Rails.application.load_tasks unless Rake::Task.task_defined?("reminders:send") }

  it "runs the reminders job immediately" do
    allow(SendDueDateRemindersJob).to receive(:perform_now)

    Rake::Task["reminders:send"].execute

    expect(SendDueDateRemindersJob).to have_received(:perform_now)
  end
end
