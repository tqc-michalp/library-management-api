# frozen_string_literal: true

FactoryBot.define do
  factory :borrowing do
    book
    reader
    borrowed_at { Time.current }
    due_at { borrowed_at + Borrowing::LOAN_PERIOD }

    trait :returned do
      returned_at { borrowed_at + 7.days }
    end
  end
end
