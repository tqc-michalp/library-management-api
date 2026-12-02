class Borrowing < ApplicationRecord
  LOAN_PERIOD = 30.days

  belongs_to :book
  belongs_to :reader

  scope :active, -> { where(returned_at: nil) }

  validates :borrowed_at, :due_at, presence: true
  validate :due_after_borrowed, :returned_not_before_borrowed

  def active? = returned_at.nil?

  def overdue?(now = Time.current) = active? && due_at < now

  private

  def due_after_borrowed
    errors.add(:due_at, "must be after borrowed_at") if borrowed_at && due_at && due_at <= borrowed_at
  end

  def returned_not_before_borrowed
    errors.add(:returned_at, "can't be before borrowed_at") if borrowed_at && returned_at && returned_at < borrowed_at
  end
end
