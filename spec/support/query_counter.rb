# frozen_string_literal: true

module QueryCounter
  # Number of SQL statements (excluding schema/transaction bookkeeping) executed by the block.
  def count_queries(&)
    count = 0
    counter = lambda do |*, payload|
      count += 1 unless payload[:cached] || %w[SCHEMA TRANSACTION].include?(payload[:name])
    end
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &)
    count
  end
end

RSpec.configure do |config|
  config.include QueryCounter, type: :request
  config.include QueryCounter, type: :model
end
