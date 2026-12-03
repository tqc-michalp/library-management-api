# frozen_string_literal: true

# Idempotent demo data: safe to run repeatedly (`bin/rails db:seed`).
# Borrowings are created relative to the current date (only when none exist yet), so a fresh
# database always shows history, an overdue loan and loans due in 3 days / today (reminders).
# Demo data only: `db:prepare` seeds every new database, so never let it reach test or production.
return unless Rails.env.development?

book_rows = [
  [ "000001", "Solaris", "Stanisław Lem" ],
  [ "000002", "Quo Vadis", "Henryk Sienkiewicz" ],
  [ "000003", "Ferdydurke", "Witold Gombrowicz" ],
  [ "000004", "The Doll", "Bolesław Prus" ],
  [ "000005", "Pan Tadeusz", "Adam Mickiewicz" ],
  [ "000006", "The Cyberiad", "Stanisław Lem" ],
  [ "000007", "Flights", "Olga Tokarczuk" ],
  [ "000008", "The Witcher: The Last Wish", "Andrzej Sapkowski" ],
  [ "000009", "Dune", "Frank Herbert" ],
  [ "000010", "The Master and Margarita", "Mikhail Bulgakov" ]
]

reader_rows = [
  [ "100001", "Anna Nowak", "anna.nowak@example.com" ],
  [ "100002", "Jan Kowalski", "jan.kowalski@example.com" ],
  [ "100003", "Maria Wiśniewska", "maria.wisniewska@example.com" ],
  [ "100004", "Piotr Zieliński", "piotr.zielinski@example.com" ]
]

ActiveRecord::Base.transaction do
  books = book_rows.to_h do |serial_number, title, author|
    [ serial_number, Book.create_with(title:, author:).find_or_create_by!(serial_number:) ]
  end
  readers = reader_rows.to_h do |card_number, name, email|
    [ card_number, Reader.create_with(name:, email:).find_or_create_by!(card_number:) ]
  end

  if Borrowing.none?
    today = Date.current
    at = ->(days_ago, hour: 11) { (today - days_ago).in_time_zone.change(hour:) }
    lend = ->(serial, card, days_ago, returned_after: nil) do
      borrowing = BorrowBook.call(book: books.fetch(serial), reader: readers.fetch(card), now: at.(days_ago))
      ReturnBook.call(book: books.fetch(serial), now: at.(days_ago - returned_after)) if returned_after
      borrowing
    end

    # History (returned loans)
    lend.("000001", "100002", 120, returned_after: 21)
    lend.("000001", "100003", 80, returned_after: 30)
    lend.("000002", "100004", 60, returned_after: 10)
    lend.("000005", "100001", 50, returned_after: 35)

    # Active loans
    lend.("000001", "100001", 27)              # due in 3 days -> "due soon" reminder
    lend.("000002", "100002", 30)              # due today     -> "due today" reminder
    lend.("000003", "100003", 45)              # overdue
    lend.("000004", "100004", 5)               # recently borrowed
    lend.("000006", "100001", 12)
  end
end

puts "Seeds: #{Book.count} books, #{Reader.count} readers, " \
     "#{Borrowing.count} borrowings (#{Borrowing.active.count} active)."
