# Decisions (from the Fox OS Master Plan board, 11.12.2026)

## Name
Base = **Fox Hub** (Chaldean 33, root 6, matches the owner's Moolank). Always write "Fox Hub" in full (Angelo Hub is a different product). Trademark and domain check still open.

## Focus
- 2027: only two products, OrderBell and the Owner Cockpit. Voice is an OrderBell add-on.
- No own POS or TSE: connect to existing POS systems.
- Thin base first, grow slowly. First priority: restaurant menu app (OrderBell), live at Shree Rathnam about 18.12.2026 as it is; the base must not delay it.
- Stop rules: fewer than 5 paying outside restaurants by 31.05.2027 means no new modules; no paying outside cockpit customer by 31.08.2027 means it stays internal.

## Independence rule
The base holds only identity and rights. Every module must keep running when Fox Hub is down.
1. Guests never touch Fox Hub (menu, QR ordering, payment, kitchen monitor run inside the module).
2. Logged-in people keep working: short signed tokens, each module checks them itself and keeps the last rights.
3. One queue per module: daily totals, events and audit entries wait in the module and are sent when Fox Hub is back.
4. Fox Hub stays small: few functions, managed Postgres in the EU, automatic backups, tested restore.
5. Reuse first for login: Supabase Auth or Microsoft Entra, not our own code.
6. Freeze after tag v1.0, only additions. A status monitor warns before the customer notices.

Still stops during an outage: new logins, rights changes, new invitations. Reports reach the investor late.

## Reuse first, build last
1. Use an existing service as it is. 2. Connect it through its API or MCP and keep only our skin and rights on top. 3. Build only what no service does: rights across companies, the daily franchise report, our own rules. Every service sits behind a connections hub so it can be swapped.

## Rights model (like Microsoft)
Permission = action x resource x scope; roles are bundles; deny always wins; sensitivity labels (Normal, Finance, Shareholder-only, Personal); time-limited rights; MFA for finance roles; access review screen per company; partner access for tax adviser offices.

Roles: group owner, shareholder/board, investor, franchisor, company MD, site manager, accountant, tax adviser office, payroll, staff, auditor. Platform staff get zero default read access (Foxtech is a processor under Art. 28 GDPR; every company signs an AVV).

## Data
Each module owns its data. Fox Hub shares only identity, permissions, events and a report store of daily totals. Postgres with row-level security, EU region.

## Order of work (base v0)
1. Core contract v0 reviewed and tagged.
2. Base v0 extracted from Venus One: spaces, roles incl. investor, keys, audit, events, report store.
3. OrderBell login through Fox Hub only after OrderBell has run live at Shree Rathnam for 2 weeks (gate 3).
4. Daily report for own group and SR Euro Ventures franchise pilot.
5. DATEV connector (Belegvorbereitung).
