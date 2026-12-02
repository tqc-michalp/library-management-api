class Reader < ApplicationRecord
  CARD_NUMBER_FORMAT = /\A\d{6}\z/

  has_many :borrowings, dependent: :restrict_with_exception
  has_many :active_borrowings, -> { active.order(:due_at) }, class_name: "Borrowing", inverse_of: :reader

  normalizes :name, with: ->(value) { value.squish }
  normalizes :email, with: ->(value) { value.strip.downcase }

  validates :card_number, presence: true, uniqueness: true,
    format: { with: CARD_NUMBER_FORMAT, message: "must be exactly six digits", allow_blank: true }
  validates :name, presence: true, length: { maximum: 255 }
  validates :email, presence: true, uniqueness: true, length: { maximum: 255 },
    format: { with: URI::MailTo::EMAIL_REGEXP, allow_blank: true }
end
