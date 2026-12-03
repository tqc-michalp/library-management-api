# frozen_string_literal: true

class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  # Longest accepted title, author, reader name and email, in characters. The database enforces the same limit
  # (CHECK constraints; a model spec keeps both in step).
  MAX_TEXT_LENGTH = 255

  # Normalizes a title, author or reader name: whitespace is squished, and a value made only of whitespace and invisible
  # format characters (Unicode Cf, e.g. U+200B zero-width space) becomes "", so the presence validation rejects it.
  # Format characters inside visible text are kept, as they carry meaning: emoji ZWJ sequences, ZWNJ in Persian,
  # bidirectional marks, tag sequences in flags.
  NORMALIZE_TEXT = ->(value) { value.squish.then { it.match?(/\A[\p{Cf}[:space:]]*\z/) ? "" : it } }
end
