# frozen_string_literal: true

FactoryBot.define do
  factory :reader do
    sequence(:card_number) { format("%06d", it) }
    name { "Anna Nowak" }
    sequence(:email) { "reader#{it}@example.com" }
  end
end
