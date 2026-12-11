# Core contract v0 (DRAFT, 11.12.2026; precision notes in review-v0.1.md)

The agreement between Fox Hub and every module. A developer builds against this page only. After tests it is tagged v1.0 and frozen: from then on only additions, never breaking changes (a breaking change = v2, run in parallel).

## 1. Ground rules

- Two modes per module: **Standalone** (own simple login, one company, few roles, sold alone) and **Connected** (login, companies, rights from Fox Hub). The module talks to identity only through one interface, the identity adapter.
- Independence: Fox Hub holds only identity, rights, keys, audit and daily totals. Guests never touch Fox Hub. Modules keep running when Fox Hub is down.
- The module owns its data. Fox Hub never writes into a module. Modules send only events and totals, one way.
- Reuse first: login, OCR, payment, mail, printing, voice, DATEV come from ready services.

## 2. Technical decisions

- Fox Hub: Postgres on Supabase, EU region, row-level security on every table, daily backups, restore tested monthly.
- Login: Supabase Auth with MFA; "Sign in with Microsoft" as an option for M365 companies.
- OrderBell: stays on Cloudflare (Worker + D1) for the 1-week go-live. D1 has no row-level security, so every query filters by company_id and tests prove it. Move to Postgres only if needed later.
- Venus One and Cockpit: Postgres.
- Secrets in a vault (Cloudflare/Supabase secrets), never in code.

## 3. Things (data model)

- Group > Company > Site. Space = person, company or group.
- User, Membership (user in company/site with role), Role (bundle of rights), Label (Normal, Finance, Shareholder-only, Personal).
- Every table in every module has company_id (and site_id where it fits) from day one.

## 4. Rights

- Right = action : resource : scope. Actions: view, upload, create, edit, approve, export, admin.
- Scope inherits downwards: group > company > site > folder.
- Roles are bundles; a person can get extra rights or a block. Block always wins.
- Labels: Finance and Shareholder-only need an explicit right; Shareholder-only is never part of MD/manager roles.
- MFA required for finance, shareholder, investor and admin roles.
- Rights travel as a signed, versioned snapshot. Modules check locally, keep the last snapshot up to 24 h, refresh when Fox Hub answers.

## 5. Login token

- Short signed token (15 min) + refresh. Contains: user, active company, role ids, rights version, MFA yes/no.
- Modules verify the signature themselves with Fox Hub's public key. Logged-in people keep working if Fox Hub is down.
- Input-only staff (receptionist, kitchen) may use a device PIN on a registered device.

## 6. API and MCP keys

- One key = one company + listed actions + expiry date. Same right check as a person.
- Every key use is logged. Keys can be revoked in one click and rotate.

## 7. Events and queue

- Envelope: id (unique), type, version, company_id, site_id, source_module, occurred_at, payload.
- Each module has its own outbox queue. Delivery at least once; receiver ignores an id it already has (no double entries).
- Offline box (later) uses the same queue to its module, never to Fox Hub directly.
- Event types v0: order.created, order.confirmed, order.ready, order.cancelled, bill.uploaded, bill.confirmed, bill.approved, bill.exported, daily_totals.reported, user.invited, right.changed.

## 8. Daily totals (for owner, franchisor, investor)

One record per company, site and day: revenue net/gross, number of orders, food cost and %, labour cost (total only), bills paid, bills unpaid, cash, bank. Sent by the module at night; late data updates the same day.

## 9. Bill flow (Belegvorbereitung)

Status: uploaded > read > confirmed > approved > exported > paid.

- Staff or manager uploads a photo or mail.
- OCR service reads supplier, date, amount, VAT.
- Manager confirms three things in plain words: supplier, amount, what it is for (Food, Drinks, Cleaning, Repairs, Other). No account numbers.
- Accountant sees account, VAT code, booking text, confidence and the original; approves or corrects. Unsure bills first. AI learns per supplier.
- Export to DATEV (accounting:documents for the document, dxso-jobs for booking data). A qualified person confirms before export.

## 10. Audit entry

Who, when, which company, action, resource, before/after, via (screen, API, MCP). Every view of Finance or Personal data and every right change is logged. Undo where possible.

## 11. Security minimum before the first outside customer

MFA rule, secrets vault, no default access for platform staff (support access time-limited and approved), tested restore, incident plan (72 h GDPR), AVV + TOMs, penetration test.

## Not in v0 (added after freeze)

Scheduler, connections hub, memory, report screens, offline box, affiliate module.
