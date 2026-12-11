# Fox Hub

The thin base of Foxtech's platform. Fox Hub holds only what every module shares: identity, rights, keys, audit log, events and daily totals. Everything else (OrderBell, Cockpit, FoxZeit, FoxRoomy, Brain, Voice, ...) is a separate module with its own repo and its own data.

Status: DRAFT. Core contract v0 plus first database schema (migrations 0001 to 0003). Not frozen, not yet deployed to any Supabase project.

## Principles

- **Thin.** Few functions. Fox Hub is the only part shared between modules.
- **Independent.** Modules keep running when Fox Hub is down: guests never touch it, logged-in people hold short signed tokens, each module keeps a copy of the last rights and queues events and daily totals until Fox Hub is back.
- **Modules own their data.** Fox Hub never writes into a module. Modules send events and totals, one way.
- **Reuse first, build last.** Login, OCR, payment, mail, printing, voice and DATEV come from ready services. We build only rights across companies, the daily report and our own rules.
- **Freeze after v1.0.** After the tag v1.0 only additions; a breaking change is v2, run in parallel.

## Stack (decided in contract v0)

Postgres on Supabase (EU region, row-level security on every table), Supabase Auth with MFA, Cloudflare Worker for the API. Portable code: no Cloudflare-only features in the base.

## Docs

- [Core contract v0](docs/core-contract-v0.md): what a module builds against
- [Contract review v0.1](docs/review-v0.1.md): what the schema settled, what is open
- [Decisions](docs/decisions.md): independence rule, reuse-first, rights model, order of work
- `supabase/migrations/`: schema, rights check, row-level security, role templates
- `supabase/tests/`: isolation and rights tests (`PGHOST=... PGUSER=... supabase/tests/run.sh` on any Postgres 15+)

## Workflow

Work goes to branch `dev`; `main` is live and is merged by the owner only.
