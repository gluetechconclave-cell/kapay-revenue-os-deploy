# G9 — affiliate catalog ownership and legacy mapping audit

**Audit mode:** read-only catalog/data inspection of the existing Supabase Production project on 2026-12-08. No DDL, DML, grants, RLS, secrets or deployments were changed.

## Direction scope observed

All populated affiliate catalog rows in the inspected direction-scoped tables belong to **DIR-06 — Партнёрская монетизация трафика**. No records were observed in the other directions for these tables.

| Table | DIR-06 rows | Ownership evidence in current schema | Observed attribution |
|---|---:|---|---|
| `affiliate_programs` | 34 | No creator/owner/workspace column | Unknown |
| `affiliate_offers` | 34 | No creator/owner/workspace column | Unknown |
| `affiliate_advertisers` | 9 | `created_by` exists | 0/9 populated |
| `affiliate_networks` | 7 | `created_by` exists | 0/7 populated |
| `affiliate_campaigns` | 5 | `owner_id` exists | 0/5 populated |
| `affiliate_content` | 5 | No creator/owner/workspace column | Unknown |
| `affiliate_applications` | 3 | `next_action_owner` is text, not a user FK | Not reliable ownership evidence |
| `affiliate_payout_routes` | 3 | No creator/owner/workspace column | Reference data; owner unknown |

The eight tables above contain 100 rows in total. This is a current catalog count, not an ownership count. Earlier narrower counts may differ because they covered fewer affiliate tables.

Additional inspected tables:
- `affiliate_expenses`: 0 rows; `created_by` column exists.
- `affiliate_payouts`: 0 rows; `created_by` column exists.
- `user_affiliate_payout_profiles`: 0 rows; has `user_id` and personal payout instrument fields.

## Tenant classification proposal — not applied

| Data class | Proposed treatment | Reason / gate |
|---|---|---|
| Programs and offers | Direction-scoped legacy catalog, initially restricted to a designated legacy workspace | No row-level creator/owner provenance; do not infer ownership from direction or email |
| Advertisers and networks | Legacy workspace until explicit owner mapping | All current `created_by` values are NULL |
| Campaigns | Legacy workspace until explicit owner mapping | All current `owner_id` values are NULL |
| Affiliate content | Restricted legacy workspace | No creator/owner provenance |
| Applications | Restricted legacy workspace; treat `next_action_owner` as workflow text only | Not a stable Auth identity |
| Payout routes | Shared reference catalogue only after explicit review | No ownership fields; do not expose as user payout configuration by default |
| Expenses and payouts | No existing rows; future rows must be workspace-owned and audited | `created_by` exists but does not replace workspace ownership |
| User payout profiles | Remain user-owned and private | Personal payout instrument data must not become workspace-visible |

## Migration rules

1. Do not bulk-assign these rows to the only current Auth user. The schema does not prove that person created or owns them.
2. Keep all unproven legacy rows inaccessible to ordinary workspace members until a human approves an explicit mapping.
3. Record the mapping decision, approver, timestamp and source evidence in an append-only audit event.
4. Add `workspace_id` only after the workspace core exists and the chosen legacy workspace is explicitly approved.
5. Use composite tenant-safe foreign keys for program/offer/campaign/event relationships; verify cross-workspace references fail.
6. Separate public/reference catalogue publication from private workspace ownership. A row must not become globally visible merely because it is old or direction-scoped.
7. Keep personal payout profiles and instrument references outside workspace-wide read paths; finance viewers must not inherit another member's payout instrument access.

## Release blockers

- Human approval of the legacy workspace owner and data steward.
- Explicit row mapping for the 100 populated DIR-06 records.
- Review whether programs/offers should be reusable shared catalogue entries or tenant-owned commercial records; do not make that choice from current schema shape alone.
- A documented ownership policy for applications, content and payout routes.
- A migration dry-run against an isolated staging database, followed by preflight proving no unmapped rows, orphaned references or cross-workspace links.
- Separate security review for user payout profiles.

**No ownership was inferred and no Production changes were made by this audit.**
