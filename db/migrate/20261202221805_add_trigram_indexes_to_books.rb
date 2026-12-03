# frozen_string_literal: true

# Trigram indexes for Book.search (`title ILIKE '%q%' OR author ILIKE '%q%'`; ADR 25). Built concurrently so a large
# catalogue keeps accepting writes meanwhile; pg_trgm is a trusted extension, so the database owner can enable it.
class AddTrigramIndexesToBooks < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    enable_extension "pg_trgm"
    add_index :books, :title, using: :gin, opclass: :gin_trgm_ops, name: "index_books_on_title_trigram", algorithm: :concurrently
    add_index :books, :author, using: :gin, opclass: :gin_trgm_ops, name: "index_books_on_author_trigram", algorithm: :concurrently
  end
end
