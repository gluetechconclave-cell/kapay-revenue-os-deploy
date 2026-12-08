# Affiliate tenant ownership — evidence and migration decision

**Status:** design-only; no affiliate DDL/RLS applied.  
**Source:** read-only Supabase catalog and aggregate audit, 2026-12-07.  
**Privacy:** no row contents, contact values, account identifiers or payout details were exported.

## 1. Current aggregate inventory

| Table | Rows | Creator evidence | Current decision |
|---|---:|---:|---|
| affiliate_advertisers | 5 | created_by 0/5 | restricted legacy; manual classification |
| affiliate_applications | 3 | created_by 0/3 | private/restricted; contains application and tax-residence fields |
| affiliate_campaigns | 5 | owner_id 0/5, created_by 0/5 | operational workspace candidate; no legacy owner proof |
| affiliate_content | 5 | created_by 0/5 | operational workspace candidate; no legacy owner proof |
| affiliate_networks | 7 | created_by 0/7 | restricted legacy reference data |
| affiliate_offers | 30 | created_by 0/30 | restricted legacy reference data |
| affiliate_programs | 30 | created_by 0/30 | restricted legacy reference data |
| affiliate_payout_routes | 3 | no owner field | restricted configuration; not a user payout instrument |
| **Total configuration/setup rows** | **88** | **0 creator assignments** | **no automatic backfill** |

The current event/performance tables are empty: affiliate_clicks, affiliate_conversions, affiliate_commissions, affiliate_expenses, affiliate_payouts and affiliate_tracking_links all have zero rows in this audit. Empty tables are suitable for a forward-only workspace creation contract after schema review, but that does not authorize retroactive ownership assumptions.

## 2. Verified relationship graph

- affiliate_programs → affiliate_networks, affiliate_advertisers
- affiliate_offers → affiliate_programs
- affiliate_applications → affiliate_networks, affiliate_programs
- affiliate_campaigns → affiliate_offers
- affiliate_content → affiliate_campaigns, affiliate_offers
- affiliate_tracking_links → affiliate_campaigns, affiliate_offers
- affiliate_clicks → affiliate_campaigns, affiliate_offers
- affiliate_conversions → affiliate_campaigns, affiliate_offers, affiliate_clicks
- affiliate_commissions → affiliate_conversions, affiliate_offers, affiliate_payouts
- affiliate_expenses → affiliate_campaigns
- affiliate_payouts → affiliate_networks
- affiliate_payout_routes → directions only

Existing FKs generally connect IDs without enforcing same-workspace ownership. The affiliate graph therefore needs composite workspace FKs after each source table's ownership contract is settled.

## 3. Ownership classification

### A. Operational workspace records — proposed forward model

`affiliate_campaigns`, `affiliate_content`, `affiliate_tracking_links`, `affiliate_clicks`, `affiliate_conversions`, `affiliate_expenses`, `affiliate_commissions`, `affiliate_payouts`.

These represent campaign operations, traffic events and commercial/finance results. New rows should carry a workspace scope. For events received from a tracking link or campaign, the server should derive workspace from that verified parent; do not trust a free-form direction_id as tenant ownership. For manual finance entries, require a workspace-authorized server path and explicit finance role checks.

### B. Reference/configuration records — restricted pending product decision

`affiliate_networks`, `affiliate_programs`, `affiliate_offers`, `affiliate_advertisers`, `affiliate_payout_routes`.

These may eventually become either:
- platform-curated, immutable catalogue records shared through a controlled read API; or
- workspace-owned records copied into a workspace with new IDs and validated FK remapping.

The current direction_id and missing creator evidence do not prove that these are global/public catalogue data. Do not expose or auto-copy the 75 existing rows.

### C. Sensitive application data — private by default

`affiliate_applications` contains application contact/account fields and tax-residence/business profile information. Keep the three legacy rows restricted. Future design should separate:
- private applicant identity/contact/tax data, scoped to the submitting user; and
- non-sensitive workspace application workflow state, visible only to authorized workspace roles.

Do not make the whole application row visible to every workspace member by adding a workspace_id alone.

### D. Personal finance and payout instruments — remain user-scoped

`user_financial_profiles`, `user_financial_instruments`, `user_tax_scenarios`, and `user_affiliate_payout_profiles` remain tied to auth.uid(). Do not migrate them to workspace ownership. A workspace payout ledger may refer to a user-owned payout profile through a narrowly scoped, permission-checked reference; it must not expose bank/payment instrument details to other members.

## 4. Security decisions

- Existing affiliate tables use direction-based RLS; this is not a tenant boundary.
- Do not use direction_id as a substitute for workspace_id.
- Do not backfill any of the 88 legacy rows based only on their direction or the fact that the current database has one active user.
- Do not publish reference data merely because it looks reusable.
- For new writes, enforce workspace membership and direction-module access together.
- Finance write permissions require a finance-specific authorization contract; the generic CRM writer helper is not sufficient for payout/commission mutation.
- Keep personal payout instrument and tax records user-scoped and separate from workspace-level finance ledger data.
- Event ingestion must derive tenant scope from a verified campaign/tracking-link parent or trusted server-side mapping, not from browser-supplied direction metadata.

## 5. Next implementation gates

1. Inventory exact RLS policies and table grants for all affiliate tables, including tracking links and payout routes.
2. Define the platform catalogue promotion workflow and a redacted application-private data model.
3. Design workspace ownership for campaigns/content first, with explicit mapping and same-workspace composite FK contracts.
4. Add workspace scope to currently empty event tables only after parent derivation is tested.
5. Define finance-specific roles, RPC/trigger audit and payout reconciliation ownership before adding finance writes.
6. Run two-workspace integration tests in ephemeral PostgreSQL.
7. Only after all tests and owner mapping are approved, prepare a separate Production cutover proposal.

## 6. Files and current safety boundary

- CRM + touchpoints integration: `tests/crm-tenant-migration-integration-contract.sql`.
- Touchpoints ownership draft: `docs/sql/TOUCHPOINTS-TENANT-ADDITIVE-DRAFT.sql`.
- No affiliate migration or RLS policy is included in `supabase/migrations/`.
- Production has not been modified; no affiliate data was backfilled or exposed.
