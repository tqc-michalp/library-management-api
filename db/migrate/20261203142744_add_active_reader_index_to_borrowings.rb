# frozen_string_literal: true

# A reader's active borrowings, in due order (Reader#active_borrowings, GET /readers/:card_number), read from an index
# of active loans only, so the cost follows the reader's current loans instead of their whole history (ADR 32).
# Built concurrently so a large borrowings table keeps accepting writes meanwhile.
class AddActiveReaderIndexToBorrowings < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :borrowings, %i[reader_id due_at], where: "returned_at IS NULL",
      name: "index_borrowings_on_reader_id_active", algorithm: :concurrently
  end
end
