# frozen_string_literal: true

# Reader representation (docs/API.md). With `active_borrowings: true`, expects
# `active_borrowings: :book` to be preloaded.
class ReaderSerializer
  def self.summary(reader)
    { card_number: reader.card_number, name: reader.name, email: reader.email }
  end

  def initialize(reader, active_borrowings: false)
    @reader = reader
    @active_borrowings = active_borrowings
  end

  def as_json(*)
    json = self.class.summary(@reader)
    if @active_borrowings
      json[:active_borrowings] = @reader.active_borrowings.map { BorrowingSerializer.new(it, reader: false).as_json }
    end
    json
  end
end
