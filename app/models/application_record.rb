class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  # Longest accepted title, author, reader name and email, in characters. The database enforces the same limit
  # (CHECK constraints; a model spec keeps both in step).
  MAX_TEXT_LENGTH = 255
end
