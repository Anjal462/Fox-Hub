# Contract review: v0 to v0.1 (11.12.2026)

Review of `core-contract-v0.md` while writing the schema. Gaps found, what was decided, what is still open. The schema in `supabase/migrations/` implements v0.1.

## Settled in the schema (contract text is now precise)

| Topic | Decision | Where |
|---|---|---|
| Hierarchy | `orgs` of kind group, company or person; a company may have one group parent; sites hang under companies only. Group rights inherit to its companies. | 0001, 0002 |
| Right form | action : resource : label, scope from the membership (org or one site). `resource 'orders'` covers `orders.*`; `*` covers all. `admin` implies every action on that resource and label. | 0002 `has_right` |
| Labels | normal, finance, shareholder_only, personal. A label must be granted explicitly; no label implies another. | 0001 |
| Block wins | `user_rights` with effect `deny` beats any role or allow. Blocks match the exact action (a block on `admin` does not block `view`). | 0002 |
| MFA | Any label other than normal, and any `admin` action, requires `aal2` in the token. Without MFA the right check returns false. | 0002 |
| Shareholder-only | Roles with `no_shareholder` can never carry it (database trigger). All roles except `group_owner` and `shareholder` have the flag. | 0002 |
| Time limits | `memberships.expires_at` and `user_rights.expires_at` end rights by themselves; revoked rows never count. | 0002 |
| Keys | One key = one company, listed rights, mandatory `expires_at`, only a hash stored, hash column unreadable for people. A key never reaches the group above its company. | 0001, 0002 |
| Audit | Every change to memberships, user rights, keys and key rights is logged by trigger, append only (also for the service role). Reading the log needs MFA. | 0002 |
| Events | Envelope `id` is the primary key; delivery at least once, a repeated id is ignored (`on conflict do nothing`). Only the service role writes. | 0001 |
| Daily totals | Primary key (company, site, day); labour cost is a total only. Read needs finance label (MFA). | 0001 |
| Rights snapshot | `orgs.rights_version` goes up on every rights change (also for child companies of a group). Modules compare it with their snapshot. | 0002 |
| Support | Role `support` has no rights. Support access is a time-limited, approved membership or user right. | 0003 |

## Resolved wording in the contract

- Section 4: "Block always wins" now means an explicit `deny`, and MFA is checked inside the right check, not only at login.
- Section 5: the token carries `aal` (MFA level) as provided by Supabase Auth; modules treat a token without `aal2` as no rights for non-normal labels.
- Section 7: `site_id` is optional in the event envelope; daily totals require it.

## Open, to decide before v1.0

1. **Partner access** (tax adviser office manages its own staff and is granted a client's bookkeeping module). Not in the schema yet. Proposal: a `partner_grants` table (client org, partner org, role) and a membership check through the partner org. Needed before the adviser's clients are onboarded, not for the first customers.
2. **Resource list.** Resources are free text today (`orders`, `bills`, `reports.daily`, ...). Before v1.0 each module registers its resources so typos cannot create dead rights.
3. **Signing keys.** Token signing and the public key endpoint rely on Supabase Auth defaults. Decide: custom claims hook for `company_id` and `rights_version`, or a Fox Hub token endpoint.
4. **Rights snapshot format** for modules (JSON shape, signature). To be written with the module SDK.
5. **Group depth.** One level (group > company) is enforced. Franchise groups with sub-groups need a second level; decide with the SR Euro Ventures pilot.
6. **Retention and deletion** per data type (GDPR vs. payslip retention) is a module concern, but the audit log retention needs a rule.
7. **Standalone mode.** The identity adapter interface is not defined yet; part of the module SDK.

## Pending decisions from the board that touch this

- The four yes/no questions on page p14 (two products only, no own POS, franchise pilot, white-label). Item 5 above and the report store shape depend on the franchise pilot answer.
- Trademark and domain check for "Fox Hub".
