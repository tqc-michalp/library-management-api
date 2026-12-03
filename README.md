# Library Management API

JSON API for library staff: add, list, inspect and delete books, register readers, borrow and return books
(30-day loans), with email reminders three days before and on the due date.
Rails 8.1 (API-only) · Ruby 4.0 · PostgreSQL 19 · Solid Queue.

## Quick start

Requires Docker only (Engine 25+ with Compose v2.20+) — no secrets, master key or local Ruby.

```sh
docker compose up --build
curl -i http://localhost:3000/up        # 200 when the app is ready
```

This starts PostgreSQL, the API on http://localhost:3000 and a Solid Queue worker. On first boot all databases are
created and seeded with demo data: 10 books, 4 readers and loans relative to today — history, an overdue loan,
one due in 3 days and one due today. Swagger UI: http://localhost:3000/api-docs
(served in every environment, unauthenticated like the API itself — see ADR 19).
Reset everything with `docker compose down -v`. A volume left by an earlier PostgreSQL 18 checkout is not upgraded:
PostgreSQL 19 starts an empty cluster beside the old data (the app seeds it again); `docker compose down -v` once
removes the stale data.

## Try it

```sh
# Books with availability; filter, search, paginate
curl -s 'localhost:3000/api/v1/books?status=borrowed&q=lem&per_page=10'
# One book with its full borrowing history (borrow/return dates, reader)
curl -s localhost:3000/api/v1/books/000001
# Add a book, lend it, return it
curl -s -X POST localhost:3000/api/v1/books -H 'Content-Type: application/json' \
  -d '{"serial_number":"004217","title":"Solaris","author":"Stanisław Lem"}'
curl -s -X POST localhost:3000/api/v1/books/004217/borrow -H 'Content-Type: application/json' -d '{"card_number":"100002"}'
curl -s -X POST localhost:3000/api/v1/books/004217/return
# Delete a book (409 book_currently_borrowed while on loan)
curl -s -X DELETE localhost:3000/api/v1/books/004217
# Readers
curl -s -X POST localhost:3000/api/v1/readers -H 'Content-Type: application/json' \
  -d '{"card_number":"200001","name":"Ewa Lis","email":"ewa@example.com"}'
curl -s localhost:3000/api/v1/readers/100001     # with active loans
```

Every error has the same shape: `{"error": {"code": "book_already_borrowed", "message": "...", "details": {...}}}`.
Full contract: [`docs/API.md`](docs/API.md).

### Reminders

A recurring Solid Queue task runs hourly from 08:00 to 20:00 (Europe/Warsaw); reruns skip reminders already sent.
To see it now:

```sh
docker compose exec web bin/rails reminders:send | grep "Due-date reminders"  # run the job now (safe to repeat)
docker compose exec jobs sh -c 'sleep 2; cat tmp/mails/*'  # both emails in full, as the worker delivered them
docker compose logs jobs | grep -E 'NOT sent|Subject:'     # log proof: each email is marked NOT sent
```

The seeded loans produce one "due soon" and one "due today" email (`1 due_soon, 1 due_today`); a second run reports
`0 due_soon, 0 due_today` and sends nothing. Between 08:00 and 20:00 the hourly task may already have sent them after
startup — then the first run reports zeros too and the emails are already in `tmp/mails`.
Templates are browsable at http://localhost:3000/rails/mailers/borrowing_reminder_mailer. No real email is sent.

## Key design decisions

Details and alternatives: [`docs/DECISIONS.md`](docs/DECISIONS.md); structure: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md);
post-implementation audit: [`docs/audits/2026-12-02-architecture-audit.md`](docs/audits/2026-12-02-architecture-audit.md) (in Polish).

- **Natural keys:** six-digit `serial_number` / `card_number` stored as strings (leading zeros), used in URLs.
- **Invariants enforced twice:** model validations for friendly errors, PostgreSQL constraints for truth —
  CHECKs for formats, text lengths and dates, unique indexes (case-insensitive email via `citext`) and a **partial unique index**
  allowing at most one active borrowing per book.
- **Status is derived** from the active borrowing, so availability and history can never disagree.
- **Search** (`q`) uses `pg_trgm` GIN indexes on title and author: substring search stays fast on large catalogues.
- **Concurrency:** borrow/return/delete lock the book row; a lost race on the index still maps to a clean 409.
  A threaded spec proves only one of four simultaneous borrows wins.
- **Thin layers:** controllers for HTTP, two command objects (`BorrowBook`, `ReturnBook`) for multi-record use cases,
  plain Ruby serializers; typed domain errors mapped to one error envelope in one place.
- **Reminders:** an hourly daytime job selects loans by due *date* in the library time zone and claims each reminder
  with an atomic conditional `UPDATE`, so reruns and parallel workers never double-send; missed runs are retried.
- **Contract kept honest:** request specs validate every response against strict schemas and generate
  `docs/openapi.yaml`; CI fails if it is stale. List and detail endpoints run a constant number of queries (tested).
- **Demo runtime:** compose uses the development environment on purpose (logs with email payloads, mailer previews,
  no secrets); the same Dockerfile builds a production image by default.

## Beyond the brief

- **Readers resource** (create, list, show with active loans) — borrowing needs a registered reader.
- **Filtering, search and pagination** on the book list, plus an `overdue` flag — what a staff screen needs first.
- **Concurrency safety, uniform errors and OpenAPI/Swagger UI** — so the API is safe and self-describing for clients.
- **Reminder retries** — hourly daytime runs and a 1–3 day "due soon" window, so a deploy or outage does not drop a reminder.

## Limitations

- No authentication or authorization (out of scope per the brief).
- Deleting a book deletes its borrowing history; readers cannot be edited or deleted; no renewals or loan limits.
- Reminders are at-most-once. A failed enqueue releases its claim and is retried by the next hourly run, but a
  process crash between claim and enqueue loses that reminder, and Action Mailer's delivery job does not retry a
  failed delivery (a real SMTP setup would add `retry_on` for transient errors). No overdue notices. Each reminder is
  claimed and enqueued on its own (ADR 10), so a run with ~2,100 due loans takes ~1.2 s; the batch query is 3.5 ms
  (ADR 32).
- Emails are never actually sent; production SMTP and deployment are not configured.
- Offset pagination counts rows per request. Search terms shorter than three characters cannot use the trigram indexes
  and scan the table (ADR 25). Single library time zone.

## Ideas for improvement

- Staff authentication (API tokens) and an audit trail of who lent/returned what.
- Soft delete or archiving for books to keep historical loans; reader management (update, deactivate).
- Business rules: loan renewals, per-reader limits, blocking readers with overdue books, overdue notices.
- Transactional outbox for at-least-once reminder delivery; real email provider with delivery tracking.
- Keyset pagination for large catalogues; idempotency keys for POST requests.

## Local development (without Docker)

Ruby from `.ruby-version` and PostgreSQL; point to the database with `PGHOST`, `PGPORT`, `PGUSER`, `PGPASSWORD`.

```sh
bin/setup --skip-server   # gems, databases, seeds
bin/dev                   # API on :3000;  bin/jobs for the worker
bin/ci                    # rubocop, bundler-audit, brakeman, rspec, OpenAPI drift check
```

Working agreements (commands, conventions, definition of done): [`AGENTS.md`](AGENTS.md).

## AI-assisted development

Built with [Claude Code](https://claude.com/claude-code) as a pair programmer: it drafted code, specs and docs in
small reviewed commits (marked with a `Co-Authored-By` trailer). The architecture and trade-offs were decided, and
every change reviewed and verified, by the author. [`AGENTS.md`](AGENTS.md) is the shared rulebook that both humans
and the agent follow — it shows how the work was organized.
