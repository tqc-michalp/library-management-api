# Database backstop for the text validations (ADR 24): title, author, reader name and email are not blank and at most
# 255 characters. 255 is ApplicationRecord::MAX_TEXT_LENGTH written as a literal, so this migration never changes;
# the model specs check that the model and the database accept and reject the same lengths.
class AddTextChecksToBooksAndReaders < ActiveRecord::Migration[8.1]
  MAX_LENGTH = 255
  COLUMNS = { books: %i[title author], readers: %i[name email] }.freeze

  def change
    reversible { |direction| direction.up { verify_existing_rows } }

    COLUMNS.each do |table, columns|
      columns.each { |column| add_check_constraint table, condition(column), name: "#{table}_#{column}_not_blank_max_length" }
    end
  end

  private

  def condition(column) = "btrim(#{column}) <> '' AND char_length(#{column}) <= #{MAX_LENGTH}"

  # Rows written past the validations cannot be fixed without losing or inventing data (a blank title, a truncated
  # name), so stop with the offending ids and let an operator correct them, instead of failing on a bare constraint error.
  def verify_existing_rows
    offending = COLUMNS.flat_map do |table, columns|
      columns.filter_map do |column|
        ids = select_values("SELECT id FROM #{table} WHERE NOT (#{condition(column)}) ORDER BY id LIMIT 20")
        "#{table}.#{column} (ids: #{ids.join(', ')})" if ids.any?
      end
    end
    return if offending.empty?

    raise "Blank or longer than #{MAX_LENGTH} characters, fix before migrating: #{offending.join('; ')}"
  end
end
