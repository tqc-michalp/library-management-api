# frozen_string_literal: true

class Book < ApplicationRecord
  SERIAL_NUMBER_FORMAT = /\A\d{6}\z/
  STATUSES = %w[available borrowed].freeze

  has_many :borrowings, dependent: :delete_all
  # Scoped views of `borrowings`, which owns deletion. `current_borrowing` is what lists preload; read the active
  # borrowing through `#active_borrowing`, which also uses a loaded `history`.
  has_one :current_borrowing, -> { active }, class_name: "Borrowing", inverse_of: :book, dependent: nil
  # Every borrowing, newest first (ties broken by id).
  has_many :history, -> { order(borrowed_at: :desc, id: :desc) }, class_name: "Borrowing", inverse_of: :book,
    dependent: nil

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

  # Queries the database: use it to decide (e.g. under the book lock). `status` describes loaded records instead.
  def borrowed? = borrowings.active.exists?

  # The active borrowing, if any: use this rather than the `current_borrowing` association when reading. A loaded
  # history already contains it (at most one per book), so it is taken from there instead of another query; otherwise
  # from `current_borrowing`.
  def active_borrowing = history.loaded? ? history.find(&:active?) : current_borrowing

  def status = active_borrowing ? "borrowed" : "available"

  # Deletes the book together with its borrowing history; refuses while it is on loan.
  def destroy_unless_borrowed!
    with_lock do
      raise BookCurrentlyBorrowedError.new(serial_number) if borrowed?

      destroy!
    end
  end
end
