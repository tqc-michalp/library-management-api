# Library Management API

JSON API for library staff: manage books and readers, borrow and return books (30-day loans),
with email reminders before and on the due date. Rails 8.1 · Ruby 4.0 · PostgreSQL · Solid Queue.

> Work in progress: books, readers, borrowing and returning are implemented; email reminders follow in the next PR.

## Quick start

Requires Docker only (Engine 25+ with Compose v2.20+) — no secrets or local Ruby needed.

```sh
docker compose up --build
curl -i http://localhost:3000/up        # 200 when the app is ready
```

This starts PostgreSQL, the API on http://localhost:3000 and a Solid Queue worker. On first boot the databases are
created and seeded with demo books, readers and loans (history, overdue, due soon). Swagger UI:
http://localhost:3000/api-docs (served in every environment, unauthenticated like the API itself — see ADR 19).
Reset everything with `docker compose down -v`.

## Try it

```sh
# Books with status; filter and search
curl -s 'localhost:3000/api/v1/books?status=borrowed&q=lem'
# One book with its full borrowing history
curl -s localhost:3000/api/v1/books/000001
# Add a book, lend it to a reader, return it
curl -s -X POST localhost:3000/api/v1/books -H 'Content-Type: application/json' \
  -d '{"serial_number":"004217","title":"Solaris","author":"Stanisław Lem"}'
curl -s -X POST localhost:3000/api/v1/books/004217/borrow -H 'Content-Type: application/json' -d '{"card_number":"100002"}'
curl -s -X POST localhost:3000/api/v1/books/004217/return
# Errors share one envelope, e.g. 409 when deleting a borrowed book
curl -s -X DELETE localhost:3000/api/v1/books/000001
```

## Documentation

- [`docs/API.md`](docs/API.md) — HTTP contract: endpoints, payloads, error codes ([`openapi.yaml`](docs/openapi.yaml) is generated from the specs)
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — structure, data model, invariants, concurrency
- [`docs/DECISIONS.md`](docs/DECISIONS.md) — design decisions and trade-offs
- [`AGENTS.md`](AGENTS.md) — how to work on the code: commands, conventions, definition of done
