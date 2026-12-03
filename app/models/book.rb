# frozen_string_literal: true

class Book < ApplicationRecord
  SERIAL_NUMBER_FORMAT = /\A\d{6}\z/

  has_many :borrowings, dependent: :delete_all
  # A scoped view of `borrowings`, which owns deletion.
  has_one :current_borrowing, -> { active }, class_name: "Borrowing", inverse_of: :book, dependent: nil

  normalizes :title, :author, with: NORMALIZE_TEXT

  validates :serial_number, presence: true, uniqueness: true,
    format: { with: SERIAL_NUMBER_FORMAT, message: "must be exactly six digits", allow_blank: true }
  validates :title, :author, presence: true, length: { maximum: MAX_TEXT_LENGTH }

  scope :borrowed, -> { where(id: Borrowing.active.select(:book_id)) }
  scope :available, -> { where.not(id: Borrowing.active.select(:book_id)) }
  scope :search, ->(query) {
    pattern = "%#{sanitize_sql_like(query)}%"
    where("books.title ILIKE :pattern OR books.author ILIKE :pattern", pattern:)
  }

  def borrowed? = borrowings.active.exists?

  # Deletes the book together with its borrowing history; refuses while it is on loan.
  def destroy_unless_borrowed!
    with_lock do
      raise BookCurrentlyBorrowedError.new(serial_number) if borrowed?

      destroy!
    end
  end
end
