# API contract

Authoritative HTTP contract for API consumers (library staff tools). Base URL: `http://localhost:3000`.
A machine-readable OpenAPI 3.1 document is generated from the request specs into
[`openapi.yaml`](openapi.yaml) and browsable in Swagger UI at `/api-docs`.

## Conventions

- JSON in and out (`Content-Type: application/json`). Versioned under `/api/v1`. No authentication (out of scope).
- Resources are addressed by natural keys: books by `serial_number`, readers by `card_number`.
  Both are strings of exactly six digits (`"004217"`) — leading zeros are significant.
- Timestamps are ISO 8601 with the library offset (`Europe/Warsaw`), e.g. `"2026-12-02T10:15:00.000+01:00"`.
- Request bodies are flat objects (`{"title": "..."}`); wrapping in the resource name (`{"book": {...}}`) is also accepted.
- Success responses: `{ "data": ... }`. Lists add pagination `meta`:
  `{ "data": [...], "meta": { "page": 1, "per_page": 25, "total_count": 42, "total_pages": 2 } }`.
- Pagination: `page` (1–1 000 000, default 1), `per_page` (1–100, default 25). Other values → `400`.
  A page past the end returns an empty `data` array.

## Validation rules

Inputs are checked in two steps. Malformed input is rejected with `400 bad_request` (`details.param` names the field):
every attribute must be a JSON **string** — `123456`, `true`, objects and arrays are not coerced — and no value
anywhere in the path, query or body may contain a NUL byte. Well-formed values are then validated by the model;
failures return `422 validation_failed` with all messages per field.

| Field | Normalization | Rules (422 message) |
|---|---|---|
| `serial_number`, `card_number` | none (spaces are not stripped) | required; exactly six digits `^[0-9]{6}$` (`must be exactly six digits`); unique (`has already been taken`) |
| `title`, `author`, `name` | `squish`: trimmed, inner whitespace collapsed | required, so a value of only whitespace and invisible format characters (e.g. U+200B) is blank (`can't be blank`); at most 255 characters after normalization |
| `email` | trimmed and lower-cased | required; valid address (`URI::MailTo::EMAIL_REGEXP`, `is invalid`); at most 255 characters; unique case-insensitively |
| `card_number` (borrow) | none | required string (400 otherwise); unknown card → `404 Reader not found` |
| `status`, `q` (book list) | none | strings; `status` is `available` or `borrowed` (400 otherwise); `q` matches title or author case-insensitively |

Uniqueness is guaranteed by unique indexes too: when a concurrent request creates the same value first,
the response is the same `422` (`has already been taken`).

## Errors

Every error uses one envelope; `details` is always present (possibly `{}`):

```json
{ "error": { "code": "validation_failed", "message": "Validation failed", "details": { "serial_number": ["has already been taken"] } } }
```

| Status | `code` | When |
|---|---|---|
| 400 | `bad_request` | Malformed JSON body or `Content-Type` header, missing body or parameter, a parameter of the wrong JSON type or containing a NUL byte, invalid query parameter; `details.param` names it when known |
| 404 | `not_found` | Unknown book, reader or route (including `/`); `message` names the resource (`"Reader not found"`) |
| 409 | `book_already_borrowed` | Borrowing a book that is currently borrowed (`details.serial_number`) |
| 409 | `book_not_borrowed` | Returning a book that is not borrowed (`details.serial_number`) |
| 409 | `book_currently_borrowed` | Deleting a book that is currently borrowed (`details.serial_number`) |
| 413 | — | Request body over 64 KB, refused by the web server before the app reads it. Plain-text body `Payload Too Large`: Puma does not route this status through its error handler |
| 422 | `validation_failed` | Invalid attributes; `details` maps field → messages. A duplicate serial number, card number or email is reported this way even when a concurrent request created it first |
| 500 | `internal_error` | Unexpected server error; no internals are exposed |
| 501 | `not_implemented` | Unknown HTTP method (e.g. `FOO`), rejected by the web server before routing |

A known method on a path that does not support it is an unknown route (`404 not_found`). Any other HTTP error raised
by the framework or the web server (Puma) uses the same envelope with a status-derived code (e.g. `503 service_unavailable`).
In the production image Thruster, the proxy in front of Puma, answers a malformed request (request line, header or
`Content-Length`) itself (plain-text `400`).

## Representations

**Book**

```json
{
  "serial_number": "004217",
  "title": "Solaris",
  "author": "Stanisław Lem",
  "status": "borrowed",
  "current_borrowing": {
    "reader": { "card_number": "000123", "name": "Anna Nowak", "email": "anna@example.com" },
    "borrowed_at": "2026-12-01T10:00:00.000+01:00",
    "due_at": "2026-12-31T10:00:00.000+01:00",
    "returned_at": null,
    "overdue": false
  }
}
```

`status` is `available` or `borrowed`; `current_borrowing` is `null` when available.

**Reader:** `{ "card_number": "000123", "name": "Anna Nowak", "email": "anna@example.com" }`.
Emails are stored lower-cased and are unique case-insensitively.

**Borrowing:** `{ "book": {serial_number, title, author}, "reader": {card_number, name, email}, "borrowed_at", "due_at", "returned_at", "overdue" }`.
`due_at` = `borrowed_at` + 30 days (same wall-clock time in the library zone); `returned_at` is `null` while active;
`overdue` is `true` for an active borrowing after its due date: the book is due on the calendar day of `due_at`
(library zone) and overdue from the next day. When nested under a book or a reader, the parent is omitted.

## Endpoints

| Method & path | Body / query | Success | Errors |
|---|---|---|---|
| `GET /up` | — | `200` (health check) | `500` |
| `POST /api/v1/books` | `serial_number`, `title`, `author` | `201` Book | 400, 422 |
| `GET /api/v1/books` | `status` (`available`\|`borrowed`), `q` (substring of title or author, case-insensitive), `page`, `per_page` | `200` list of Book, ordered by `serial_number` | 400 |
| `GET /api/v1/books/:serial_number` | — | `200` Book + `borrowings` (full history incl. the active one, newest first) | 404 |
| `DELETE /api/v1/books/:serial_number` | — | `204` (book and its history are deleted) | 404, 409 `book_currently_borrowed` |
| `POST /api/v1/books/:serial_number/borrow` | `card_number` | `201` Borrowing | 400, 404 (book or reader), 409 `book_already_borrowed` |
| `POST /api/v1/books/:serial_number/return` | — | `200` Borrowing | 404, 409 `book_not_borrowed` |
| `POST /api/v1/readers` | `card_number`, `name`, `email` | `201` Reader | 400, 422 |
| `GET /api/v1/readers` | `page`, `per_page` | `200` list of Reader, ordered by `card_number` | 400 |
| `GET /api/v1/readers/:card_number` | — | `200` Reader + `active_borrowings` (soonest due first) | 404 |
| `GET /api-docs` | — | Swagger UI (`/api-docs/openapi.yaml` is the document) | — |

Readers, the `status`/`q` filters and `overdue` go beyond the brief; see [ADR 19](DECISIONS.md#19-scope-beyond-the-brief).
