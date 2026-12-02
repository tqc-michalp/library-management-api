# Library Management API

JSON API for library staff: manage books and readers, borrow and return books (30-day loans),
with email reminders before and on the due date. Rails 8.1 · Ruby 4.0 · PostgreSQL · Solid Queue.

> Work in progress: foundation is in place; endpoints and reminders follow in the next PRs.

## Quick start

Requires Docker only — no secrets or local Ruby needed.

```sh
docker compose up --build
curl -i http://localhost:3000/up        # 200 when the app is ready
```

This starts PostgreSQL, the API on http://localhost:3000 (databases are prepared on first boot) and a
Solid Queue worker. Reset everything with `docker compose down -v`.

## Documentation

- [`docs/API.md`](docs/API.md) — HTTP contract: endpoints, payloads, error codes
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — structure, data model, invariants, concurrency
- [`docs/DECISIONS.md`](docs/DECISIONS.md) — design decisions and trade-offs
- [`AGENTS.md`](AGENTS.md) — how to work on the code: commands, conventions, definition of done
