# frozen_string_literal: true

# Database backstop for the text validations (ADR 24): title, author, reader name and email are not blank and at most
# 255 characters. 255 is ApplicationRecord::MAX_TEXT_LENGTH written as a literal, so this migration never changes;
# the model specs check that the model and the database accept and reject the same lengths.
#
# Like the trigram indexes, it does not block writes while it scans: each constraint is added NOT VALID (a brief
# ACCESS EXCLUSIVE lock, no scan; new writes are checked from then on) and validated separately under SHARE UPDATE
# EXCLUSIVE. That needs statements outside one DDL transaction, so every step is safe to run again after a failure.
class AddTextChecksToBooksAndReaders < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  MAX_LENGTH = 255
  COLUMNS = { books: %i[title author], readers: %i[name email] }.freeze

  def change
    reversible { |direction| direction.up { verify_existing_rows } }

    each_check do |table, column, name|
      add_check_constraint table, condition(column), name:, validate: false, if_not_exists: true
    end

    reversible { |direction| direction.up { each_check { |table, _, name| validate_check_constraint table, name: } } }
  end

  private

  def each_check
    COLUMNS.each { |table, columns| columns.each { |column| yield table, column, "#{table}_#{column}_not_blank_max_length" } }
  end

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
