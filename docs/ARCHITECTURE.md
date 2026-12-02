# Architecture

> **Status:** everything except [reminders](#reminders) is implemented; reminders land in the next PR.

## Shape

A Rails 8.1 API-only modular monolith backed by PostgreSQL. One process type serves HTTP (Puma),
another runs background jobs (Solid Queue, `bin/jobs`). No extra layers beyond what the domain needs:

```
HTTP ─▶ controllers/api/v1 ─▶ operations (multi-record use cases) ─▶ models ─▶ PostgreSQL
              │                                                     ▲
              └─▶ serializers (response hashes)        jobs/mailers ┘  (reminders)
```

- **Controllers** (`app/controllers/api/v1`) translate HTTP ↔ Ruby: strong params, status codes, serializers,
  pagination (`Pagination` concern). Simple CRUD calls models directly. The `StrictParams` concern rejects NUL bytes
  anywhere in the request and non-string scalar inputs (400) before they reach models or PostgreSQL.
- **Operations** (`app/operations`: `BorrowBook`, `ReturnBook`) own a transaction and a row lock for use cases
  touching several records. `.call(...)` returns the affected borrowing or raises a domain error.
- **Models** hold validations, associations, query scopes and single-aggregate behavior
  (`Book#destroy_unless_borrowed!`).
- **Serializers** (`app/serializers`) are plain Ruby objects building the hashes defined in `docs/API.md`;
  controllers preload what they need, so list and detail endpoints run a constant number of queries
  (asserted in request specs).
- **Errors**: domain failures raise `ApplicationError` subclasses (`status` + `code`);
  `ApplicationController` maps them and Active Record/param errors to the envelope in `docs/API.md`.
  Everything else (unknown routes, unexpected exceptions) reaches `config.exceptions_app` = `JsonExceptionsApp`,
  a plain Rack endpoint rendering the same envelope (`500 internal_error` without details). Unhandled exceptions are
  reported through `Rails.error`, the hook for an error-tracking service (none is configured).

## Data model

| Table | Columns | Constraints |
|---|---|---|
| `books` | `serial_number`, `title`, `author`, timestamps | `serial_number` unique, CHECK `~ '^\d{6}$'`; title/author NOT NULL |
| `readers` | `card_number`, `name`, `email` (citext), timestamps | `card_number` unique, CHECK `~ '^\d{6}$'`; `email` unique (case-insensitive) |
| `borrowings` | `book_id`, `reader_id`, `borrowed_at`, `due_at`, `returned_at`, timestamps (+ reminder columns, see [Reminders](#reminders)) | FKs; partial UNIQUE (`book_id`) WHERE `returned_at IS NULL`; CHECK `due_at > borrowed_at`; CHECK `returned_at >= borrowed_at` |

A book's status is derived, not stored: it is *borrowed* iff it has a borrowing with `returned_at IS NULL`
(`has_one :current_borrowing`). History is the set of all its borrowings. Deleting a book deletes its borrowings
(`dependent: :delete_all`); readers cannot be deleted, so their history stays intact.

## Invariants

Each is checked in Ruby (friendly 4xx) **and** enforced by the database (safe under concurrency and against code
paths that skip validations). Model specs exercise both layers, the latter with validations bypassed.

| Invariant | Model | Database |
|---|---|---|
| Serial / card number is exactly six digits | format validation | CHECK constraint |
| Serial / card number / email unique | uniqueness validation | unique index (citext for email) |
| At most one active borrowing per book | `BorrowBook` checks under lock (409, not a model validation — see ADR 16) | partial unique index |
| Due after borrow; return not before borrow | validations | CHECK constraints |
| `due_at` = `borrowed_at` + 30 days | set by `BorrowBook` | NOT NULL + CHECK `due_at > borrowed_at` |

## Concurrency

`BorrowBook`, `ReturnBook` and `Book#destroy_unless_borrowed!` run in a transaction holding `SELECT … FOR UPDATE`
on the book row, so concurrent requests for the same book are serialized (a spec races four threads; exactly one
borrows). Should anything bypass the lock, the partial unique index rejects a second active borrowing; the resulting
`RecordNotUnique` is mapped to `409 book_already_borrowed`. Concurrent creates with the same serial number, card
number or email pass validation but are caught by unique indexes; `ApplicationController` maps the index to its field
and answers `422 validation_failed` (`"has already been taken"`), exactly like the validation, so clients see one code.

## Reminders

A Solid Queue recurring task (`config/recurring.yml`) runs a job every morning in `Europe/Warsaw`. It selects active
borrowings whose due **date** (in the library time zone) is 1–3 days ahead (`due_soon`, so a missed run is caught up)
or today (`due_today`), using an index on `due_at` for active rows. Each reminder is *claimed* atomically
(`UPDATE … SET <kind>_sent_at = now WHERE id = ? AND <kind>_sent_at IS NULL`) before the mail is enqueued,
so reruns and concurrent workers never send duplicates (at-most-once delivery). Emails are not really sent:
in the demo setup the full payload is visible in the logs and via mailer previews.

## Runtime

`compose.yaml` runs `db` (PostgreSQL 18), `web` (Puma on :3000; prepares databases and seeds on first boot)
and `jobs` (Solid Queue worker, started once `web` is healthy). Solid Queue uses its own `queue` database.
`db/seeds.rb` (development only) is idempotent and creates borrowings relative to the current date (history, overdue, due in 3 days,
due today) so every feature is demonstrable on a fresh database.

## API documentation

Request specs in `spec/requests/api` are written with the rswag DSL. Running them validates every response against
the schemas in `spec/swagger_helper.rb` (undocumented properties fail), and `bin/rails rswag:specs:swaggerize`
writes `docs/openapi.yaml` from the same metadata. CI fails when the committed document is stale.
