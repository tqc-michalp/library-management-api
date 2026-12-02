# Architecture

> **Status:** foundation implemented (error handling, time zone, runtime setup).
> Data model and operations land in the next PR, reminders in the one after; this note tracks progress.

## Shape

A Rails 8.1 API-only modular monolith backed by PostgreSQL. One process type serves HTTP (Puma),
another runs background jobs (Solid Queue, `bin/jobs`). No extra layers beyond what the domain needs:

```
HTTP ─▶ controllers/api/v1 ─▶ operations (multi-record use cases) ─▶ models ─▶ PostgreSQL
              │                                                     ▲
              └─▶ serializers (response hashes)        jobs/mailers ┘  (reminders)
```

- **Controllers** translate HTTP ↔ Ruby: strong params, status codes, serializers. Simple CRUD calls models directly.
- **Operations** (`BorrowBook`, `ReturnBook`) own a transaction and row locks for use cases touching several records.
- **Models** hold validations, associations and query scopes.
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
| `borrowings` | `book_id`, `reader_id`, `borrowed_at`, `due_at`, `returned_at`, `due_soon_reminder_sent_at`, `due_today_reminder_sent_at`, timestamps | FKs; partial UNIQUE (`book_id`) WHERE `returned_at IS NULL`; CHECK `returned_at >= borrowed_at` |

A book's status is derived, not stored: it is *borrowed* iff it has a borrowing with `returned_at IS NULL`.
History is the set of all its borrowings.

## Invariants

Each is validated in the model (friendly 422) **and** enforced by the database (safe under concurrency
and against code paths that skip validations).

| Invariant | Model | Database |
|---|---|---|
| Serial / card number is exactly six digits | format validation | CHECK constraint |
| Serial / card number / email unique | uniqueness validation | unique index (citext for email) |
| At most one active borrowing per book | `BorrowBook` checks under lock | partial unique index |
| Return not before borrow | validation | CHECK constraint |
| `due_at` = `borrowed_at` + 30 days | set by `BorrowBook` | NOT NULL |

## Concurrency

`BorrowBook`, `ReturnBook` and book deletion run in a transaction holding `SELECT … FOR UPDATE` on the book row,
so concurrent requests for the same book are serialized. Should anything bypass the lock, the partial unique index
rejects a second active borrowing; the resulting `RecordNotUnique` is mapped to `409 book_already_borrowed`.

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
