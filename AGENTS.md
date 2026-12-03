# AGENTS.md

Rules for anyone changing this repository — humans and AI agents alike.

## Document map

Each document is authoritative for one thing. On conflict, the responsible document wins;
a mismatch between docs and code is a bug, fixed in the same PR that introduced it.

| Document | Authoritative for |
|---|---|
| `AGENTS.md` | How to work: commands, conventions, definition of done |
| `docs/API.md` | HTTP contract: endpoints, payloads, status codes, error codes. There is no UI, so this is also the consumer-facing (UX) contract — no separate UX doc. |
| `docs/openapi.yaml` | Machine-readable form of the same contract. Generated from request specs — never edit by hand. |
| `docs/ARCHITECTURE.md` | Code structure, data model, invariants, concurrency, background jobs |
| `docs/DECISIONS.md` | Why things are the way they are (short ADRs) |
| `README.md` | Reviewer overview: quick start, summary, limitations, ideas |
| `docs/audits/` | Dated audit reports (in Polish): findings, measurements, recommendations. A snapshot, not authoritative for current behavior |

`CLAUDE.md` only imports this file.

## Commands

| Task | Command |
|---|---|
| Run everything (demo) | `docker compose up --build` → http://localhost:3000 |
| Local setup | `bin/setup --skip-server` (needs PostgreSQL; configure via `PGHOST`/`PGPORT`/`PGUSER`/`PGPASSWORD`) |
| Run locally | `bin/dev` (API) and `bin/jobs` (Solid Queue worker) |
| Tests | `bin/rspec` |
| Regenerate OpenAPI | `RAILS_ENV=test bin/rails rswag:specs:swaggerize` (commit `docs/openapi.yaml`) |
| Demo data | `bin/rails db:seed` (idempotent; development only) |
| Check Solid Queue config | `bin/jobs-check` (queue/recurring config and pool sizes; fails on warnings) |
| Send reminders now | `bin/rails reminders:send` (emails: `tmp/mails`, logs; previews at `/rails/mailers`) |
| Lint | `bin/rubocop` (`-a` to autocorrect) |
| Security | `bin/brakeman --no-pager` and `bin/bundler-audit check --update` (refreshes the advisory database first) |
| Full local CI | `bin/ci` after `bin/setup` (same checks as GitHub Actions; needs network: the gem audit refreshes its advisory database) |

## Where code goes

- `app/controllers/api/v1/` — HTTP only: params, status codes, rendering. No business rules.
  Shared controller helpers (e.g. `Pagination`) live in `app/controllers/concerns/`.
- `app/models/` — validations, associations, scopes; invariants are also enforced by DB constraints.
- `app/operations/` — use cases spanning several records (e.g. borrow, return): transaction + locking.
- `app/serializers/` — plain Ruby objects mapping records to response hashes; derived values (status, overdue, …)
  belong to the model.
- `app/errors/` — typed domain errors (`ApplicationError` subclasses with `status` and `code`).
- `app/jobs/`, `app/mailers/` — background work and reminder emails.
- `spec/` mirrors `app/`. Endpoint specs live in `spec/requests/api/v1/` and use the rswag DSL with a response
  `schema` (shared schemas in `spec/swagger_helper.rb`); behavior-only cases may use plain `it` blocks.

## Conventions

- API under `/api/v1`, JSON only, resources addressed by natural keys (`serial_number`, `card_number`).
- Errors: raise a typed `ApplicationError` subclass (or let Active Record raise); never render error JSON
  ad hoc. `ApplicationController` maps exceptions to the envelope defined in `docs/API.md`.
- RuboCop: omakase style plus the `Lint`, `Performance`, `Rails` and `RSpec` cops (ADR 31). Suppress a cop only inline,
  next to the code, with the reason (`# rubocop:disable Cop -- why`).
- Ruby files start with `# frozen_string_literal: true` (RuboCop enforces it; ADR 26). Generated schema dumps are exempt.
- Ruby version lives in `.ruby-version` (ADR 27); on upgrade change the Dockerfile `RUBY_VERSION` default with it
  (the image build fails if they differ). `Gemfile.lock` targets `x86_64-linux`, `aarch64-linux` and `arm64-darwin`
  (ADR 28).
- Time: app time zone is `Europe/Warsaw`; use `Time.current` / `Date.current`, never `Time.now`.
- Migrations: reversible; pair every invariant with a DB constraint. Development has two databases
  (primary + Solid Queue `queue`), so roll back with `bin/rails db:rollback:primary`.
- New gems, layers or abstractions need a reason recorded in `docs/DECISIONS.md`.
- Never commit secrets, `.env*`, `config/*.key`, or anything outside the project's scope.
- Branches: one focused branch per PR off up-to-date `main`.
- Commits: small, [Conventional Commits](https://www.conventionalcommits.org/) in English, each leaving the build green.
  AI-assisted commits keep the `Co-Authored-By` trailer.

## Definition of done

1. Behavior covered by specs (request specs for every endpoint incl. error paths; model specs for invariants,
   including the database constraint with validations bypassed). Endpoint changes regenerate `docs/openapi.yaml`.
2. `bin/ci` passes locally; GitHub Actions is green.
3. Docs updated in the same PR when behavior, contract or structure changes.
4. For changes touching runtime setup: `docker compose up --build` verified with a curl smoke test.
5. PR description lists what changed, how it was verified (with real output), and known risks.
