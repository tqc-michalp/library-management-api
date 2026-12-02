# API contract

Authoritative HTTP contract for API consumers (library staff tools). Base URL: `http://localhost:3000`.

> **Status:** conventions, error envelope and `GET /up` are implemented.
> Resource endpoints below are specified contract-first and land in the next PR;
> this note is removed when they do.

## Conventions

- JSON in and out (`Content-Type: application/json`). Versioned under `/api/v1`. No authentication (out of scope).
- Resources are addressed by natural keys: books by `serial_number`, readers by `card_number`.
  Both are strings of exactly six digits (`"004217"`) — leading zeros are significant.
- Timestamps are ISO 8601 with the library offset (`Europe/Warsaw`), e.g. `"2026-12-02T10:15:00.000+01:00"`.
- Request bodies are flat objects (`{"title": "..."}`); wrapping in the resource name (`{"book": {...}}`) is also accepted.
- Success responses: `{ "data": ... }`. Lists add pagination `meta`:
  `{ "data": [...], "meta": { "page": 1, "per_page": 25, "total_count": 42, "total_pages": 2 } }`.
- Pagination: `page` (≥ 1, default 1), `per_page` (1–100, default 25). Out-of-range values → `400`.

## Errors

Every error uses one envelope; `details` is always present (possibly `{}`):

```json
{ "error": { "code": "validation_failed", "message": "Validation failed", "details": { "serial_number": ["has already been taken"] } } }
```

| Status | `code` | When |
|---|---|---|
| 400 | `bad_request` | Malformed JSON body or `Content-Type` header, missing parameter, invalid query parameter (`details.param`) |
| 404 | `not_found` | Unknown book, reader or route (including `/`) |
| 409 | `book_already_borrowed` | Borrowing a book that is currently borrowed |
| 409 | `book_not_borrowed` | Returning a book that is not borrowed |
| 409 | `book_currently_borrowed` | Deleting a book that is currently borrowed |
| 409 | `conflict` | Concurrent write lost a uniqueness race |
| 422 | `validation_failed` | Invalid attributes; `details` maps field → messages |
| 500 | `internal_error` | Unexpected server error; no internals are exposed |

Any other HTTP error raised by the framework uses the same envelope with a status-derived code
(e.g. `405 method_not_allowed`).

## Representations

**Book**

```json
{
  "serial_number": "004217",
  "title": "Solaris",
  "author": "Stanisław Lem",
  "status": "borrowed",
  "current_borrowing": {
    "borrowed_at": "2026-12-01T10:00:00.000+01:00",
    "due_at": "2026-12-31T10:00:00.000+01:00",
    "overdue": false,
    "reader": { "card_number": "000123", "name": "Anna Nowak", "email": "anna@example.com" }
  }
}
```

`status` is `available` or `borrowed`; `current_borrowing` is `null` when available.
`overdue` is `true` when an active borrowing is past `due_at`.

**Reader:** `{ "card_number": "000123", "name": "Anna Nowak", "email": "anna@example.com" }`

**Borrowing:** `{ "book": {serial_number, title, author}, "reader": {card_number, name, email}, "borrowed_at", "due_at", "returned_at", "overdue" }`.
`due_at` = `borrowed_at` + 30 days; `returned_at` is `null` while active.

## Endpoints

| Method & path | Body / query | Success | Errors |
|---|---|---|---|
| `GET /up` | — | `200` (health check) | `500` |
| `POST /api/v1/books` | `serial_number`, `title`, `author` | `201` Book | 400, 409 `conflict`, 422 |
| `GET /api/v1/books` | `status` (`available`\|`borrowed`), `q` (title/author, case-insensitive), `page`, `per_page` | `200` list of Book, ordered by `serial_number` | 400 |
| `GET /api/v1/books/:serial_number` | — | `200` Book + `borrowings` (full history, newest first; Borrowing without `book`) | 404 |
| `DELETE /api/v1/books/:serial_number` | — | `204` (book and its history are deleted) | 404, 409 `book_currently_borrowed` |
| `POST /api/v1/books/:serial_number/borrow` | `card_number` | `201` Borrowing | 400, 404 (book or reader), 409 `book_already_borrowed` |
| `POST /api/v1/books/:serial_number/return` | — | `200` Borrowing | 404, 409 `book_not_borrowed` |
| `POST /api/v1/readers` | `card_number`, `name`, `email` | `201` Reader | 400, 409 `conflict`, 422 |
| `GET /api/v1/readers` | `page`, `per_page` | `200` list of Reader, ordered by `card_number` | 400 |
| `GET /api/v1/readers/:card_number` | — | `200` Reader + `active_borrowings` (Borrowing without `reader`) | 404 |

Readers are an addition beyond the brief: a borrowing must reference an existing reader, so staff need a way to register one.
