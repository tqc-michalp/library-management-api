# frozen_string_literal: true

class Reader < ApplicationRecord
  CARD_NUMBER_FORMAT = /\A\d{6}\z/

  has_many :borrowings, dependent: :restrict_with_exception
  # A scoped view of `borrowings`, which owns deletion.
  has_many :active_borrowings, -> { active.order(:due_at) }, class_name: "Borrowing", inverse_of: :reader, dependent: nil

  normalizes :name, with: NORMALIZE_TEXT
  normalizes :email, with: ->(value) { value.strip.downcase }

  validates :card_number, presence: true, uniqueness: true,
    format: { with: CARD_NUMBER_FORMAT, message: "must be exactly six digits", allow_blank: true }
  validates :name, presence: true, length: { maximum: MAX_TEXT_LENGTH }
  validates :email, presence: true, uniqueness: true, length: { maximum: MAX_TEXT_LENGTH },
    format: { with: URI::MailTo::EMAIL_REGEXP, allow_blank: true }
end
