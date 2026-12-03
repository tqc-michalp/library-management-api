# Decisions

Short ADRs: what was decided, why, and what was rejected. Newest last. Change a decision by adding a new entry.

### 1. API-only Rails modular monolith, versioned under `/api/v1`
**Why:** small domain, one team; a monolith is the simplest thing that works. Versioning costs one namespace and
leaves room for breaking changes. **Alternatives:** separate services (no benefit at this size), GraphQL (overkill).

### 2. Natural keys as six-digit strings, enforced twice
`serial_number` / `card_number` are strings matching `^\d{6}$`, unique, validated in models and enforced by
CHECK constraints and unique indexes; routes use them directly. **Why:** they are the identifiers staff actually use;
strings keep leading zeros; DB constraints keep data valid under races and bulk writes.
**Alternatives:** integers (lose `000123`), exposing surrogate ids (staff would need a lookup step).

### 3. Borrowings table as the single source of status and history
Status is derived from an active borrowing (`returned_at IS NULL`); a partial unique index allows at most one per book.
**Why:** no duplicated state to drift; history comes for free. **Alternatives:** `borrowed` flag on books
(two sources of truth), separate history table (duplication).

### 4. Pessimistic row lock for borrow/return/delete
**Why:** correctness is simple to reason about and contention per book is negligible; the partial unique index is a
backstop. **Alternatives:** optimistic locking (needs client retries), advisory locks (less explicit).

### 5. Command objects in `app/operations` for multi-record use cases
`BorrowBook`, `ReturnBook`: one public `call`, own transaction and locking; invariants stay in models.
**Why:** keeps controllers thin and use cases testable without HTTP. Plain CRUD stays in controllers — no service
layer for its own sake. **Alternatives:** fat models (callbacks spread across aggregates), interactor gems (unneeded).

### 6. Typed domain errors and one error envelope
`ApplicationError` subclasses declare HTTP `status` and a stable `code`; one place maps exceptions to
`{ error: { code, message, details } }`. Errors outside controllers (routing, request parsing, unexpected
exceptions) go through `config.exceptions_app`, a plain Rack app rendering the same envelope — it must not re-parse
a broken request; Puma's `lowlevel_error_handler` reuses it for requests rejected before Rails (e.g. `501` for an
unknown method). **Why:** consistent, machine-readable errors everywhere; controllers stay free of error branching.
Unexpected exceptions are not rescued in controllers: clients get `500 internal_error` without internals, and the
exception is logged and reported via `Rails.error` (subscribe an error tracker there; none is configured).

### 7. Plain Ruby serializers
**Why:** a handful of small representations; explicit hashes are easy to read and to keep N+1-free.
**Alternatives:** jbuilder / Alba / jsonapi-serializer (extra dependency and DSL for little gain).

### 8. Deleting a book deletes its history
**Why:** the brief asks for deletion; a borrowed book cannot be deleted (409), so no active loan is lost.
**Trade-off:** past loans of that book disappear. **Alternative:** soft delete (`discarded_at`) keeps history but
adds filtering everywhere — listed as an improvement.

### 9. Library time zone `Europe/Warsaw`
Timestamps are stored in UTC; due dates and reminder days are computed in the library zone.
**Why:** "due today" must mean the library's today, not UTC's.

### 10. Reminders: daily recurring job with atomic per-reminder claims
**Why:** Solid Queue is already in the stack (no Redis/cron); claiming via `UPDATE … WHERE sent_at IS NULL`
makes the job idempotent across reruns and workers. **Trade-off:** at-most-once — a crash between claim and
enqueue loses one reminder, preferred over duplicate emails. **Alternatives:** per-borrowing scheduled jobs
(fragile when due dates or returns change), transactional outbox (more machinery than needed).
*Schedule refined by ADR 21 (hourly 08–20).*

### 11. `docker compose up` runs the development environment
**Why:** reviewer convenience — full logs including email payloads, mailer previews at `/rails/mailers`, no
secrets or master key needed. To keep the demo honest and safe, the API is published on `127.0.0.1` only and
`RAILS_DETAILED_ERRORS=false` turns off debug pages, so errors follow the API contract. The same `Dockerfile` builds a
production image by default (build args select the environment). **Alternative:** production mode in compose would
need a secret key base and extra config to expose previews and mail payloads, for no benefit in a demo.

### 12. Solid Queue in development, with its own database
**Why:** the compose `jobs` worker behaves as in production; `config/recurring.yml` defines the same recurring tasks
for development and production. **Alternative:** the async adapter (no recurring tasks, jobs die with the web process).

### 13. Generated Rails 8 defaults: remove Kamal, keep the rest
Kamal (`config/deploy.yml` with placeholder servers) was removed: deployment is out of scope and a fake deploy
target would mislead. Solid Cache/Cable and Thruster stay as Rails defaults; the generated production Dockerfile is
kept, only parametrized with `RAILS_ENV` / `BUNDLE_WITHOUT` build args for compose (ADR 11).
*Solid Cache/Cable part superseded by ADR 23.*

### 14. RSpec + FactoryBot
**Why:** expressive request specs for the contract; factories keep test data explicit. Tests run in random order
with transactional isolation and frozen time where dates matter.

### 15. OpenAPI generated from request specs (rswag), served with Swagger UI
Request specs use the rswag DSL; responses are validated against shared schemas with additional properties
forbidden, and `docs/openapi.yaml` (OpenAPI 3.1, for nullable `$ref`s) is generated from them. CI fails on a stale
document. **Why:** the machine-readable contract cannot drift from tested behavior. Only `rswag-ui` runs in the app;
the YAML is served by a one-line controller instead of `rswag-api`, which would expose every YAML/JSON file in
`docs/`. `ostruct` is listed explicitly because `rswag-ui` needs it and Ruby 4.0 no longer ships it by default.
**Alternatives:** hand-written OpenAPI (drifts), `committee` validation against a hand-written file (two sources).

### 16. "One active borrowing per book" is not a model validation
**Why:** `BorrowBook` checks under a row lock and answers `409 book_already_borrowed`; a model uniqueness validation
would turn a lost race into a misleading `422 validation_failed`. The partial unique index is the backstop and its
error is mapped to the same 409.

### 17. Offset pagination with `page` / `per_page`
**Why:** simplest to use and to read for a staff tool with a modest catalogue; `meta` gives totals for UIs.
**Trade-off:** `COUNT(*)` per request and deep offsets get slower on large tables — keyset pagination is listed as
an improvement.

### 18. Unknown reader on borrow → 404
`POST /books/:serial_number/borrow` answers `404 not_found` ("Reader not found") for an unknown `card_number`.
**Why:** one consistent rule — referencing a record that does not exist is "not found", whatever the position of the
key. **Alternative:** 422 (the body is semantically invalid); equally defensible, less uniform here.

### 19. Scope beyond the brief
Each addition is small and serves the brief's own operations:
- **Readers resource** (create, list, show with active loans): a borrowing must reference an existing reader and
  reminders need an email, so staff need a way to register and look one up.
- **`status` and `q` filters on the book list**: "list books with their status" is most useful as "which copies are
  available" and "find by title/author"; both are a single indexed or `ILIKE` predicate.
- **`overdue` flag**: derived from `due_at`, costs nothing and answers the first question staff ask about a loan.
  A loan is due on the *calendar day* of `due_at` in `Europe/Warsaw` and overdue from the next day, so "due today"
  (reminders) and "overdue" never overlap. **Alternative:** compare timestamps (a book would turn overdue at 11:01
  on its due date).
- **Swagger UI** (`rswag-ui` + `ostruct` in the default Gemfile group): the OpenAPI document and UI are served in
  every environment, like the rest of this unauthenticated API. **Trade-off:** in a real deployment they would sit
  behind the same authentication as the API or be limited to non-production environments.

### 20. Strict input types; uniqueness races reported as validation errors
Attributes must be JSON strings and no input may contain a NUL byte; violations are `400 bad_request` (`StrictParams`
concern). **Why:** strong parameters coerce numbers (`4217` loses its leading zeros and becomes a different card) and
silently drop objects/arrays (misleading "can't be blank"); PostgreSQL rejects NUL bytes with an adapter error (500).
A unique-index violation on create means a concurrent request won the race after validation passed; it is mapped
(index → field) to the same `422 validation_failed` as the validation, so clients handle "already taken" once.
**Alternative:** `409 conflict` for the race — one condition with two codes depending on timing.

### 21. Reminder runs and windows: hourly during the day, catch-up for "due soon", none for "due today"
The job runs every hour from 08:00 to 20:00 library time (refining ADR 10's "daily"); claims make every rerun a no-op
for reminders already sent, so the extra runs only retry what a failed or missed run left behind.
`due_soon` goes to active loans due 1–3 days ahead that have not had it yet; `due_today` only on the due date.
**Why:** a deploy or outage must not silently drop a reminder — hourly runs retry within the same day, and the
`due_soon` window still catches up after a whole lost day. A "due today" email sent a day late would be wrong (the loan
is overdue by then and overdue notices are out of scope), so it is consciously dropped if the worker is down from
08:00 to 20:59 on the due date. Runs stop in the evening so nobody gets a reminder at night. A loan always starts
30 days out, so the window never fires early. If enqueuing a claimed reminder fails, the claim is released so the next
run retries it; only a process crash between claim and enqueue, or a failed delivery (Action Mailer's delivery job does
not retry; no SMTP is configured), still loses a reminder. **Alternatives:** exact "today + 3" matching once a day
(loses reminders whenever a run is missed); sending a late "due today" for overdue loans (misleading content).

### 22. No real email delivery; payloads in logs and previews
Development (and therefore the compose demo) delivers with Action Mailer's `:file` method into `tmp/mails`; the `jobs`
service logs an explicit "NOT sent, written to tmp/mails" line followed by the full message (debug level), so Action
Mailer's generic "Delivered mail" is not mistaken for a sent email, and mailer previews show both templates. That info
line identifies the borrowing and card number, never the address; the payload (personal data) is only logged at debug
level, which production does not use. Production SMTP configuration is out of scope.
**Why:** the brief asks only for observable payloads; no external service or secret needed.

### 23. No Action Cable, Solid Cable or Solid Cache
Supersedes the Solid Cache/Cable part of ADR 13. Action Cable is not loaded, `solid_cable` and `solid_cache` are not in the
bundle, and production has two databases (primary + `queue`) instead of four. `Rails.cache` is a `:null_store` in every
environment. **Why:** the API has no channels and nothing reads or writes `Rails.cache`; the defaults only added gems,
two production databases to provision and back up, and configuration to keep in step. **Trade-off:** adding real-time
features or caching later means adding them back (one gem, one database or a store setting) — with a measured need.
**Alternatives:** keep the generated defaults (unused surface); replace `gem "rails"` with individual framework gems to
drop `actioncable` from the lockfile too (non-standard Gemfile for a gem that is installed but never loaded).

### 24. Text limits enforced by the database too
`title`, `author`, reader `name` and `email` must be non-blank and at most 255 characters, checked by the models and by
CHECK constraints (`btrim(…) <> ''`, `char_length(…) <= 255`), like every other invariant. The limit lives in
`ApplicationRecord::MAX_TEXT_LENGTH` (validations and the OpenAPI schema read it); the migration keeps the literal so it
never changes, and model specs assert that model and database accept and reject the same lengths (in characters, not
bytes). The migration refuses to run while existing rows violate the rules and lists their ids: a blank title or a
truncated name cannot be repaired automatically. Like the trigram indexes (ADR 25) it does not block writes while
scanning: constraints are added `NOT VALID` outside a DDL transaction (a brief lock) and validated separately under
`SHARE UPDATE EXCLUSIVE`. **Why:** writes that skip validations (console, bulk imports, future code) must not store data
the API would reject. **Alternatives:** `varchar(255)` (length only, and changing a limit means rewriting the column
type); a domain type (more machinery for four columns).

### 25. Trigram indexes for book search
`q` matches `title ILIKE '%q%' OR author ILIKE '%q%'`; `pg_trgm` GIN indexes (`gin_trgm_ops`) on both columns let
PostgreSQL answer it with a BitmapOr of two index scans instead of reading the whole table. Measured on 100 000 books
(audit report, section 9): `GET /api/v1/books?q=lem` 50 → 4 ms, a term with no match 92 → 0.8 ms; terms of one or two
characters contain no trigram, so they still scan the table (~34 ms, unchanged), and on small tables the planner rightly
prefers a sequential scan. **Cost:** inserts are slower (10 000 books: ~60 → ~165 ms) and the indexes take about as much
space as the table (9.2 MB for 9.6 MB). The migration builds them concurrently and `pg_trgm` is a trusted extension, so no
superuser is needed. **Alternatives:** full-text search (`tsvector`; matches words, not substrings — a different
contract); a search service (unneeded at this size).

### 26. Frozen string literals in every Ruby file, enforced by RuboCop
Every hand-maintained Ruby file — `app`, `config`, `db` migrations and seeds, `lib`, `spec`, `bin/*`, `Gemfile`,
`Rakefile`, `config.ru` — starts with `# frozen_string_literal: true`. `Style/FrozenStringLiteralComment`
(`EnforcedStyle: always`) fails `bin/rubocop` for a file without it. Exempt are only the generated `db/schema.rb` and
`db/queue_schema.rb` (the schema dumper rewrites them without the comment); rubocop-rails also excludes `bin/*` from
linting, so the comment there is kept by convention rather than by the cop.
**Why it still matters on Ruby 4.0** (verified on 4.0.10): a literal without the comment is *chilled*, not frozen —
`frozen?` is false, every evaluation allocates a new String (100 000 evaluations: 100 002 allocated objects; with the
comment: 2), and mutating it succeeds, with a warning only when deprecation warnings are enabled (off by default).
With the comment, literals are frozen and deduplicated, and an accidental mutation raises `FrozenError` at once
instead of silently changing the value. Measured on the full Rack stack (allocated objects per request, identical
across runs): book list of 100 4 825 → 4 725, book with a 50-entry history 5 292 → 5 291, reader 1 601 → 1 601. The
saving is small because serializers mostly use symbols and the framework already carries the comment; the main gain
is one enforced semantics that does not wait for a future Ruby to freeze literals by default.
**Alternatives:** rely on chilled strings until then (semantics differ per file meanwhile);
`RUBYOPT=--enable=frozen-string-literal` (also applies to gems, which may still mutate literals, and depends on the
environment rather than the code).

### 27. `.ruby-version` is the single source of the Ruby version
The Gemfile reads it (`ruby file: ".ruby-version"`, so the lockfile records `RUBY VERSION` and Bundler refuses another
Ruby) and CI's `setup-ruby` reads it. A Dockerfile cannot read a file in `FROM`, so its `RUBY_VERSION` default repeats
the version; the build copies `.ruby-version` and its `bundle install` fails if the two differ. `tzinfo-data` is gone:
it was only installed on Windows and JRuby; Linux and macOS use the system zoneinfo (TZInfo reports
`ZoneinfoDataSource`), and the Dockerfile installs `tzdata` explicitly instead of relying on the base image.

### 28. Lockfile platforms: `x86_64-linux`, `aarch64-linux`, `arm64-darwin`
`x86_64-linux` (CI, Linux hosts, Docker on Intel), `aarch64-linux` (Docker Desktop on Apple Silicon builds
`linux/arm64`, and the image installs with `BUNDLE_DEPLOYMENT=1`, which refuses a platform missing from the lock) and
`arm64-darwin` (native development on Apple Silicon). Every native gem (nokogiri, pg, prism, thruster) resolves to a
precompiled build on all three. Removed: the `-gnu`/`-musl` duplicates and 32-bit `arm` (no target) and `ruby` (it
locks source variants and `mini_portile2` that none of the targets installs). Not added: `x86_64-darwin` — Intel Macs
run the Docker setup as `linux/amd64`, a plain `bundle install` (as `bin/setup` runs it) adds the local platform by
itself, and locking it would bring the source variants back. Lockfile: 20 803 → 19 165 bytes (at the time of
this change).

### 29. PostgreSQL 19 on Debian
`postgres:19-trixie` in compose and CI instead of 18 on Alpine. The volume layout is unchanged (`/var/lib/postgresql`,
versioned `PGDATA`), `citext` and `pg_trgm` are available, and migrating from scratch dumps an identical
`db/schema.rb`. Debian over Alpine: glibc collates text linguistically, while musl compares bytes despite the
`en_US.utf8` label (on Alpine `'a' < 'B'` is false and Polish names sort as `Zofia lis ćma Łukasz żaba`). Endpoints
sort only by the six-digit keys (`serial_number`, `card_number`; CHECK `^\d{6}$`), whose order is the same under any
collation, so API output is unchanged; still, development and CI should use the collation of a typical production
PostgreSQL.
**Cost:** the image grows from 304 to 477 MB. A volume created by PostgreSQL 18 is not upgraded — 19 initializes an
empty cluster beside the old data, which the demo seeds again; `docker compose down -v` removes the stale data.
The app image's `postgresql-client` is Debian trixie's 17, against a 19 server. That is fine: the schema is kept in
`db/schema.rb` (no `pg_dump` / `structure.sql`), and `psql` (`bin/rails dbconsole`) works across versions. Switching
to `structure.sql` would need the version 19 client from the PostgreSQL apt repository.
**Alternatives:** `postgres:19-alpine` initialized with `--locale-provider=icu` (sorts like glibc, 312 MB) — rejected:
production PostgreSQL typically uses the libc provider on glibc, so development and CI would collate through a
different library than production.

### 30. Puma: workers in production, bounded request bodies and shutdown, pools from thread counts
Adapted from the owner's production Puma setup, keeping only what differs from Puma 8's defaults or what this app needs.
- **Processes and threads:** production runs `WEB_CONCURRENCY` workers (default 2; Puma 8 preloads the app in cluster
  mode by itself); development, test and compose run one process. `RAILS_MAX_THREADS` stays at Rails' default of 3.
- **Database pools** are derived in `config/database.yml` from `RAILS_MAX_THREADS` and `JOB_THREADS` (Solid Queue
  worker threads, `config/queue.yml`); the queue pool adds the two connections Solid Queue uses for polling and
  heartbeats. Before, `RAILS_MAX_THREADS` had two defaults (3 threads, a pool of 5), and setting it to 3 left Solid Queue
  short of connections. `bin/jobs-check` runs `bin/jobs check` and also fails on its pool warning; `bin/ci` and GitHub
  Actions both run it on the development configuration (the test environment has no queue database and fixed pools).
- **Request bodies over 64 KB are refused** by Puma before Rails reads them. The largest valid request — a reader whose
  255-character name is sent as escaped surrogate pairs — is about 3.4 KB, and under 7 KB even with every field
  `\u`-escaped. Puma 8.1 hard-codes the 413 body
  (`Payload Too Large`) instead of calling `lowlevel_error_handler`, so this answer is plain text (`docs/API.md`).
- **Shutdown:** on SIGTERM Puma drains in-flight requests; after 8 s it aborts the rest and logs every thread's backtrace.
  Measured with a borrow blocked on a row lock and `docker stop` (SIGKILL 10 s after SIGTERM), times from SIGTERM:
  before, Docker killed the server at 10 s (exit 137), the client's connection was dropped and nothing was logged; now
  the client gets `500 internal_error` at ~8.0 s, the stuck thread is logged and the container exits at ~8.4 s
  (exit 143), ~1.6 s before SIGKILL. A request that finishes in time is still answered (201). Deployments with a longer stop grace period can raise
  `PUMA_FORCE_SHUTDOWN_AFTER`.

**Not copied:** explicit `first_data_timeout`, `persistent_timeout` and `worker_shutdown_timeout` (Puma 8's defaults
already are 30 s, 65 s and 30 s), `preload_app!` and `environment` (implied), a 64 MB body limit (that project accepts
uploads, this API does not), `PUMA_BIND` (binding stays with `rails server`: localhost in development, `BINDING` in
compose, `0.0.0.0:3000` inside the production container behind Thruster) and the control app (no tool uses it).
**Alternatives:** a Rack middleware rendering a JSON 413 (it would only see bodies Puma has already accepted, so the
limit would still need Puma); Thruster's `MAX_REQUEST_BODY` (also plain text, and only in the production image).

### 31. Engineering practices taken from the owner's production project, and the ones left out
The owner's other Rails project was reviewed for engineering practices (not product or deployment content). Adopted
where they measurably help a project of this size:
- **Bug-finding cops on top of the omakase style:** omakase loads rubocop-performance and rubocop-rails but disables
  their cops and the `Lint` department. `Lint`, `Performance`, `Rails` and `rubocop-rspec` (the one new dev gem) are now
  enabled with `NewCops: enable`, so a `bundle update` of RuboCop or a plugin can bring new cops that fail CI; the
  lockfile pins them, so that happens only on a deliberate update, which then fixes or configures the new findings.
  Lint found nothing. Of the other 20 findings, 18 were fixed (`params.expect`, explicit
  `dependent: nil` on scoped views, precise validator stubs instead of `allow_any_instance_of`, unreferenced `let!`)
  and 2 suppressed beside the code with a reason (the atomic reminder claims, ADR 10). Size metrics and i18n are off.
  `RSpec/Focus` is the reason for the plugin: `spec_helper.rb` runs only focused examples when any exist, so a committed
  `fit` would turn CI into a one-example green run. `RSpec/ScatteredSetup` skips rswag specs: its autocorrect does not
  recognize `response` blocks as groups, merged their `before` hooks and broke nine specs.
- **Refreshing the advisory database** in `bin/ci` (`bundler-audit check --update`), so a local run sees the same
  advisories as CI.
- **Explicit runtime settings** for Puma, pools and the image's Bundler (ADR 30), and a CI check of the Solid Queue
  configuration (`bin/jobs-check`).

**Left out:** rubocop-thread_safety, rubocop-rspec_rails, rubocop-factory_bot and rubocop-rake (run once: no true
positives — the two thread-safety hits are `class_attribute` values set once per class at load time); separate
`bin/lint` / `bin/quality` / `bin/security` wrappers (`bin/ci` already runs every check in order); `bin/doctor` and
container hardening (they check and harden a production host; deployment is out of scope); Redis, Sentry and a boot-time
secret validator (no cache or cable — ADR 23 —, no deployment to monitor — `Rails.error` is the hook, ADR 6 — and Rails
already refuses to boot without `secret_key_base`); pinning the base image by digest (without automated updates it
freezes security patches); the ASCII-dash content rule (typography only; it would rewrite every document); a product
changelog and version policy (no releases). Oj is evaluated with measurements in its own change.

### 32. Keys and indexes audited against every query at 1M borrowings
**Method:** 100,000 books, 20,000 readers and 962,332 borrowings, 24,450 of them active. Loans per reader: median 42,
maximum 1,233. Five books have 2,000-loan histories. Every statement of every endpoint and of the reminder job was
captured from real requests and run with `EXPLAIN (ANALYZE, BUFFERS)` on PostgreSQL 19 with default settings, warm
cache, before and after the change. Times are execution times.

**Already right:**
- Primary keys are `bigint`. Both foreign keys are NOT NULL and constrained.
- Each foreign key column has its own full index (from `t.references`). History lookup uses it (2,000 loans in
  0.09 ms), and so does book deletion (2,000 loans in 0.4 ms). The partial unique index covers only active rows.
- Every lookup by natural key, row lock, active-loan check and return is an index scan touching at most 6 buffers.

**Added: partial index (`reader_id`, `due_at`) WHERE `returned_at IS NULL`.** Before it, a reader's page read their
whole history through `index_borrowings_on_reader_id`, then filtered out returned loans and sorted the rest.

| Reader | Before | After |
|---|---|---|
| Heaviest (1,233 loans) | 0.80 ms, 105 buffers | 0.021 ms, 35 buffers |
| Median (42 loans) | 0.018 ms, 46 buffers | 0.006 ms, 4 buffers (index scan in due order, no sort) |

The cost now follows the reader's current loans instead of their lifetime history.
**Cost:**
- 768 kB of index.
- A borrow's INSERT goes from 0.023 to 0.028 ms. A return's UPDATE is unchanged, because a returned row leaves the
  partial indexes.
- The index is built concurrently, in 0.08 s at this volume.

**Rejected, with measurements:**
- **Composite (`book_id`, `borrowed_at DESC`, `id DESC`) instead of the plain `book_id` index.**
  - Gain: ordering the 2,000-loan history in SQL drops from 0.34 to 0.12 ms.
  - Cost: the index grows from 8.4 to 37 MB. The single-column index deduplicates a book's ~10 loans into one entry;
    the composite cannot.
  - The history is not paginated, and the whole 2,000-loan request takes ~44 ms, almost all of it building records
    and JSON.
  - Revisit if history gets a `LIMIT`; the composite would then stop reading the whole history.
- **`ON DELETE CASCADE` instead of `dependent: :delete_all`.**
  - Performance is the same: a 2,000-loan delete takes 0.41 ms as a cascade, or 0.37 + 0.16 ms as two statements.
  - The difference is meaning. "A borrowed book cannot be deleted" is checked under the book lock in
    `Book#destroy_unless_borrowed!`. With a cascade, a delete that skips that method (console, bulk `delete_all`)
    would silently drop an active loan.
  - With no ON DELETE action, the database refuses such a delete. So the deletion policy (ADR 8) lives only in the
    model, and the database guarantees integrity.
- **Dropping `index_borrowings_on_reader_id`.** No current query uses it after this change. It stays as the foreign
  key's index (9.4 MB): without it, deleting a reader, or `restrict_with_exception` checking for loans, would scan
  every borrowing, and a reader-history endpoint would need it.
- **Redundant or duplicate indexes:** none. The two `book_id` indexes differ: one covers all rows, the other is unique
  over active rows only. `index_readers_on_email` enforces email uniqueness.

**Measured, but no index fixes it** (README, limitations):
- Offset pagination counts the rows on every request: 1.8 ms for the unfiltered list and 7.6 ms with
  `status=available` at 100,000 books.
- Search terms shorter than three characters cannot use the trigram indexes: a seq scan of ~40 ms in this run
  (~34 ms in ADR 25's measurement, a separate run on the same volume).
- The reminder job's batch query takes 3.5 ms. The job's ~1.2 s for ~2,100 reminders goes to claiming and
  enqueueing them one by one (ADR 10), not to the query.

### 33. Serializers only map; derived values live in the models; no presenter layer
`BookSerializer` computed three domain rules: the book's status, which borrowing is the active one (taken from the
loaded history to save a query), and the history order. `Book` now owns them (`STATUSES`, `#status`,
`#active_borrowing`, an ordered `history` association), next to `Borrowing#overdue?`. The three serializers only map
records to the hashes of `docs/API.md`. `Book#borrowed?` stays a query: it decides under the book lock, while
`#status` describes records already loaded for a response.
**Verified:** 19 responses (lists, a 2,000-loan history, errors, writes, escaping), captured with time frozen on the
benchmark data of ADR 32, are byte-identical before and after.
**No View/Presenter layer:** three serializers, the only shared parts are the summaries they already reuse
(`BookSerializer.summary`, `ReaderSerializer.summary`), and no endpoint renders a record two ways. A presenter per
resource would add a layer without removing any code.
**Serializer libraries** (ADR 7 kept): each was built to produce the same bytes. The table shows render time, records
to JSON string, median µs, range over the runs:

| Library | List of 100 books | Book with 50 loans | Note |
|---|---|---|---|
| App POROs | 204–211 | 315–334 | |
| Panko 1.1 | 214–219 | 369–388 | `reader` must be a method field to keep the API key order; adds Oj |
| Alba 4.0 | 259–288 | 404–422 | |
| Blueprinter 1.3 | 424–503 | 536–551 | Fields sorted by name unless configured |

None is faster, and each adds a DSL.

### 34. JSON encoding stays on the json gem; Oj not adopted
**Method:**
- Ruby 4.0.10 with YJIT, Rails 8.1.4.1 in production mode, json 3.2.0, oj 3.17.8, measured with benchmark-ips 2.15
  (5 s per report).
- Data: the benchmark data of ADR 32. Each mode runs in its own process.
- Payloads: a list of 100 books (16,715 B), a book with 50 loans (12,305 B), a book with 2,000 loans (478,987 B).
- "Render" is what `render json:` calls, `payload.to_json(escape: false)`. "Request" is the whole stack in-process,
  database included.

Results in i/s ± standard deviation:

| Payload | json render | `Oj.optimize_rails` render | json request | `Oj.optimize_rails` request |
|---|---|---|---|---|
| List of 100 books | 4,533 ± 80 | 4,696 ± 58 (+4%) | 212.5 ± 7 | 220.9 ± 7 (+4%) |
| Book with 50 loans | 3,066 ± 64 | 3,620 ± 69 (+18%) | 618 ± 16 | 642 ± 17 (+4%) |
| Book with 2,000 loans | 75.1 ± 2 | 89.3 ± 2 (+19%) | 25.1 ± 0 | 26.2 ± 1 (+4%) |

The render gain depends on payload and machine: an independent rerun measured +7–11% for the list and +24–26% for a
book with 51 loans, so it ranges from ~4 to ~26%. The per-request gain stays ~4% in both runs.

- **Raw generation:** a fully plain hash (the parsed body) generates faster with the json gem than with Oj, and every
  variant gives the same bytes:
  - list: 64,173 ± 2,760 vs 58,921 ± 2,158 i/s,
  - 50 loans: 97,712 ± 5,743 vs 89,164 ± 3,258,
  - 2,000 loans: 2,663 ± 30 vs 2,342 ± 22.

  Oj's render gain therefore comes from its Rails encoder skipping ActiveSupport's `as_json` walk, not from writing
  JSON. It also halves allocations, from 76,000 to 40,000 objects for the 2,000-loan history.
- **`Oj.mimic_JSON` alone** changes nothing: render 4,602 / 3,078 / 75.6 i/s. ActiveSupport 8.1 encodes through
  `JSON::Coder`, not `JSON.generate`.
- **End to end:** ~4% per request, about 1.5 standard deviations. Loading records and counting dominate requests.
- **Not byte-safe:** the three payloads above are byte-identical, but `Oj.optimize_rails` ignores `escape: false`. It
  turns `<`, `>` and `&` into `\u003c` and similar, and escapes U+2028/U+2029, so any title with `&` would change the
  response bytes. Making it match needs global escape settings on top. Times, dates, `nil`, big integers,
  `BigDecimal` and `NaN` encode the same in both.

**Decision:** a ~4% gain per request does not pay for a native extension, a global patch of ActiveSupport's encoder
and an escaping difference to configure around.
**Revisit** when responses grow to megabytes and rendering dominates requests, with Oj's escaping configured to match.

### 35. dry-rb not adopted
**dry-schema / dry-validation for request contracts.** A prototype contract for `POST /books` was run against today's
behavior for ten inputs:
- It agrees on the four type/shape errors (missing `book`, `book` not an object, non-string fields), but reports them
  as nested messages, so a mapper to the `400 bad_request` + `details.param` envelope would be needed.
- It does not cover NUL bytes. `StrictParams` checks those in path, query and body for every endpoint.
- Blank values, formats and uniqueness must stay model validations backed by constraints (422, ADR 24). Declaring the
  fields `required` in the schema would turn a missing `author` from `422 can't be blank` into a schema error.

So it would replace two helpers of `StrictParams` (part of 53 lines, called in five places) with a schema per endpoint
plus an error mapper, a new DSL and seven gems (dry-validation: eight).
**dry-monads for operation results.** `BorrowBook` and `ReturnBook` raise typed errors that one `rescue_from` maps
(ADR 6), and raising is also what rolls back their locked transaction. `Success`/`Failure` values would move that
mapping into every controller and still need an exception to roll back. It adds two gems.
**dry-types / dry-struct.** There is no boundary that needs typed value objects: input is checked at the edge,
Active Record models are the domain types, and serializers produce plain hashes. It adds six gems.
**Revisit:** dry-validation pays off with many endpoints sharing nested or conditional input rules (e.g. a bulk import),
and dry-monads with operations that chain several fallible steps whose failures callers handle differently.

### 36. Compose builds one image for `web` and `jobs`, named after the compose project
**Why:** both services ran the same Dockerfile with the same build args, but each had its own `build`, so
`docker compose up --build` built twice and left two images (`<project>-web`, `<project>-jobs`, 437 MB each in
`docker images`, different IDs). Now only `web` builds, as `${COMPOSE_PROJECT_NAME}-app`, and `jobs` runs that image.
After `up` there is one `<project>-app` image, and a code change recreates both containers on the same new image ID.
**Why not a fixed tag:** an earlier `image: library-management-api:dev` was shared by every checkout on the machine, so
`up` without `--build` could start another checkout's build. Docker Compose sets `COMPOSE_PROJECT_NAME` to the project
name (the directory name, or `-p`), the same scoping its default `<project>-<service>` names have. `pull_policy: never`
makes compose build a missing image instead of first trying to pull it from Docker Hub.
**Cost:** the layers of the two old images were mostly shared through the build cache, so the gain is one build per
`up --build` and one image to inspect, not 437 MB of disk. `docker compose run jobs …` before any `up` still works: it
builds the image through `jobs`' dependency on `web`. Needs Docker Compose 2.6.1 or newer for the `COMPOSE_PROJECT_NAME`
interpolation; the healthcheck's `start_interval` already requires a newer one.
