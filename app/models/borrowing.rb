class Borrowing < ApplicationRecord
  LOAN_PERIOD = 30.days

  belongs_to :book
  belongs_to :reader

  scope :active, -> { where(returned_at: nil) }

  validates :borrowed_at, :due_at, presence: true
  validate :due_after_borrowed, :returned_not_before_borrowed

  def active? = returned_at.nil?

  # A loan is due on the calendar day of due_at in the library time zone and overdue from the next day,
  # so "due today" (reminders) and "overdue" never overlap.
  def overdue?(today = Date.current) = active? && today > due_at.to_date

  private

  def due_after_borrowed
    errors.add(:due_at, "must be after borrowed_at") if borrowed_at && due_at && due_at <= borrowed_at
  end

  def returned_not_before_borrowed
    errors.add(:returned_at, "can't be before borrowed_at") if borrowed_at && returned_at && returned_at < borrowed_at
  end
end
