# frozen_string_literal: true

FactoryBot.define do
  factory :book do
    sequence(:serial_number) { format("%06d", it) }
    title { "Solaris" }
    author { "Stanisław Lem" }
  end
end
