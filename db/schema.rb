# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_03_142744) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "citext"
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pg_trgm"

  create_table "books", force: :cascade do |t|
    t.string "serial_number", null: false
    t.string "title", null: false
    t.string "author", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author"], name: "index_books_on_author_trigram", opclass: :gin_trgm_ops, using: :gin
    t.index ["serial_number"], name: "index_books_on_serial_number", unique: true
    t.index ["title"], name: "index_books_on_title_trigram", opclass: :gin_trgm_ops, using: :gin
    t.check_constraint "btrim(author::text) <> ''::text AND char_length(author::text) <= 255", name: "books_author_not_blank_max_length"
    t.check_constraint "btrim(title::text) <> ''::text AND char_length(title::text) <= 255", name: "books_title_not_blank_max_length"
    t.check_constraint "serial_number::text ~ '^[0-9]{6}$'::text", name: "books_serial_number_six_digits"
  end

  create_table "borrowings", force: :cascade do |t|
    t.bigint "book_id", null: false
    t.bigint "reader_id", null: false
    t.datetime "borrowed_at", null: false
    t.datetime "due_at", null: false
    t.datetime "returned_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "due_soon_reminder_sent_at"
    t.datetime "due_today_reminder_sent_at"
    t.index ["book_id"], name: "index_borrowings_on_book_id"
    t.index ["book_id"], name: "index_borrowings_on_book_id_active", unique: true, where: "(returned_at IS NULL)"
    t.index ["due_at"], name: "index_borrowings_on_due_at_active", where: "(returned_at IS NULL)"
    t.index ["reader_id", "due_at"], name: "index_borrowings_on_reader_id_active", where: "(returned_at IS NULL)"
    t.index ["reader_id"], name: "index_borrowings_on_reader_id"
    t.check_constraint "due_at > borrowed_at", name: "borrowings_due_after_borrowed"
    t.check_constraint "returned_at IS NULL OR returned_at >= borrowed_at", name: "borrowings_returned_not_before_borrowed"
  end

  create_table "readers", force: :cascade do |t|
    t.string "card_number", null: false
    t.string "name", null: false
    t.citext "email", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["card_number"], name: "index_readers_on_card_number", unique: true
    t.index ["email"], name: "index_readers_on_email", unique: true
    t.check_constraint "btrim(email::text) <> ''::text AND char_length(email::text) <= 255", name: "readers_email_not_blank_max_length"
    t.check_constraint "btrim(name::text) <> ''::text AND char_length(name::text) <= 255", name: "readers_name_not_blank_max_length"
    t.check_constraint "card_number::text ~ '^[0-9]{6}$'::text", name: "readers_card_number_six_digits"
  end

  add_foreign_key "borrowings", "books"
  add_foreign_key "borrowings", "readers"
end
