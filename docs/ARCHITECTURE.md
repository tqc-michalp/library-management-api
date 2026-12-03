# Architecture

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
- **Models** hold validations, associations, query scopes, single-aggregate behavior
  (`Book#destroy_unless_borrowed!`) and derived domain values: `Book#status`, `Book#active_borrowing`, `Book#history`
  (newest first), `Borrowing#overdue?`.
- **Serializers** (`app/serializers`) are plain Ruby objects mapping records to the hashes defined in `docs/API.md`;
  they compute no rules of their own (ADR 33). Controllers preload what they need, so list and detail endpoints run a constant number of queries
  (asserted in request specs).
- **Errors**: domain failures raise `ApplicationError` subclasses (`status` + `code`);
  `ApplicationController` maps them and Active Record/param errors to the envelope in `docs/API.md`.
  Everything else (unknown routes, unexpected exceptions) reaches `config.exceptions_app` = `JsonExceptionsApp`,
  a plain Rack endpoint rendering the same envelope (`500 internal_error` without details). Unhandled exceptions are
  reported through `Rails.error`, the hook for an error-tracking service (none is configured). Requests Puma rejects
  before Rails sees them (unknown HTTP method → 501, malformed request → 400) get the same envelope from
  `JsonExceptionsApp.response` via Puma's `lowlevel_error_handler` in `config/puma.rb`, never a backtrace. Two
  answers stay plain text: a body over the 64 KB limit (Puma hard-codes its 413) and, in the production image, a
  malformed request (request line, header or `Content-Length`), which Thruster in front of Puma answers itself (400).

## Data model

| Table | Columns | Constraints |
|---|---|---|
| `books` | `serial_number`, `title`, `author`, timestamps | `serial_number` unique, CHECK `~ '^\d{6}$'`; title/author NOT NULL, CHECK not blank and ≤ 255 characters; trigram GIN indexes on title and author (search, ADR 25) |
| `readers` | `card_number`, `name`, `email` (citext), timestamps | `card_number` unique, CHECK `~ '^\d{6}$'`; `email` unique (case-insensitive); name/email CHECK not blank and ≤ 255 characters |
| `borrowings` | `book_id`, `reader_id`, `borrowed_at`, `due_at`, `returned_at`, `due_soon_reminder_sent_at`, `due_today_reminder_sent_at`, timestamps | FKs to `books` and `readers` (NOT NULL, each with a full index; no ON DELETE action); partial UNIQUE (`book_id`) WHERE `returned_at IS NULL`; partial indexes (`due_at`) and (`reader_id`, `due_at`) WHERE `returned_at IS NULL` (reminders, a reader's active loans; ADR 32); CHECK `due_at > borrowed_at`; CHECK `returned_at >= borrowed_at` |

A book's status is derived, not stored: it is *borrowed* iff it has a borrowing with `returned_at IS NULL`
(`has_one :current_borrowing`). History is the set of all its borrowings. Deleting a book deletes its borrowings
(`dependent: :delete_all`, one statement through the `book_id` index) after checking under the book lock that none is
active; the foreign keys have no ON DELETE action, so the database refuses any other delete that would drop or orphan
loans (ADR 32). Readers cannot be deleted, so their history stays intact.

## Invariants

Each is checked in Ruby (friendly 4xx) **and** enforced by the database (safe under concurrency and against code
paths that skip validations). Model specs exercise both layers, the latter with validations bypassed.

| Invariant | Model | Database |
|---|---|---|
| Serial / card number is exactly six digits | format validation | CHECK constraint |
| Serial / card number / email unique | uniqueness validation | unique index (citext for email) |
| Title, author, name, email present and ≤ `ApplicationRecord::MAX_TEXT_LENGTH` (255) characters | presence + length validations | CHECK `btrim(…) <> ''` and `char_length(…) <= 255` |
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

```
recurring task (hourly 08–20 Warsaw) ─▶ SendDueDateRemindersJob ─▶ claim (UPDATE … WHERE sent_at IS NULL)
  or `bin/rails reminders:send`                                   └─▶ BorrowingReminderMailer.deliver_later ─▶ MailDeliveryJob
```

- **Schedule:** `config/recurring.yml` runs `SendDueDateRemindersJob` hourly from 08:00 to 20:00 library time (cron with
  time zone), so a failed or missed run is retried the same day;
  the Solid Queue supervisor (`bin/jobs`, the compose `jobs` service) executes it. `bin/rails reminders:send` runs it on demand.
- **Selection:** active borrowings whose due **date** in `Europe/Warsaw` is today (`due_today`) or 1–3 days ahead
  (`due_soon`) and whose `<kind>_reminder_sent_at` is NULL. The date window is turned into a `due_at` time range,
  so the partial index on active `due_at` is used. `due_soon` covers the whole window, so even a whole lost day is caught
  up; `due_today` is not caught up after its day (by then the loan is overdue, not "due today") — ADR 21.
- **Idempotency:** each reminder is claimed with a conditional `UPDATE … SET <kind>_reminder_sent_at = now WHERE id = ?
  AND <kind>_reminder_sent_at IS NULL AND returned_at IS NULL`; only the caller that changed the row enqueues the email.
  Reruns and concurrent workers therefore never duplicate a reminder (at-most-once; ADR 10). If enqueuing the email
  raises, the claim is released (column reset to NULL) and the job fails, so the next hourly run retries it.
- **Email:** `BorrowingReminderMailer#due_soon` / `#due_today` (text + HTML) are delivered by a separate Active Job, so one
  failing delivery does not affect others. The mailer sends nothing if the book was returned after the reminder was queued,
  including when the book has since been deleted with its history (the delivery job then completes instead of failing).
- **No real email:** in development (and the compose demo) deliveries are written to `tmp/mails` (one file per
  recipient) of the process that delivers them — the `jobs` service in compose. `ApplicationMailer` logs that each
  message is NOT sent; the full message follows at debug level (development only). Previews are at
  `/rails/mailers/borrowing_reminder_mailer`.

## Runtime

`compose.yaml` runs `db` (PostgreSQL 19), `web` (Puma on :3000; prepares databases and seeds on first boot)
and `jobs` (Solid Queue worker, started once `web` is healthy). Solid Queue uses its own `queue` database; production
needs only these two (primary + `queue`; no Action Cable, no cache store — ADR 23).
`db/seeds.rb` (development only) is idempotent and creates borrowings relative to the current date (history, overdue, due in 3 days,
due today) so every feature is demonstrable on a fresh database.

### Web server and connections

`config/puma.rb` (ADR 30): single process in development, test and compose; in production (the default `Dockerfile`
target) Thruster listens on port 80 and proxies to Puma on `PORT` (3000), which forks `WEB_CONCURRENCY` workers
(default 2) of `RAILS_MAX_THREADS` threads (default 3). Database pools are sized from the same numbers in
`config/database.yml`: primary = max(web threads, `JOB_THREADS`), queue = max(web threads, `JOB_THREADS` + 2), per
process — so production web needs `WEB_CONCURRENCY` × pool connections per database. `bin/jobs-check` (`bin/ci` and
GitHub Actions, both on the development configuration) fails if Solid Queue's configuration or pool is invalid. Request bodies over 64 KB are refused (413). On SIGTERM Puma finishes
in-flight requests; after 8 s it aborts the rest with `500 internal_error` and logs thread backtraces, inside Docker's
10-second stop timeout. Thruster keeps listening while Puma drains, so new requests then get `502`.

## API documentation

Request specs in `spec/requests/api` are written with the rswag DSL. Running them validates every response against
the schemas in `spec/swagger_helper.rb` (undocumented properties fail), and `bin/rails rswag:specs:swaggerize`
writes `docs/openapi.yaml` from the same metadata. CI fails when the committed document is stale.
