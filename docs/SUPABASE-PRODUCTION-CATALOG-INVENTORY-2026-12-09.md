# Supabase production catalog inventory — 2026-12-09

**Status: read-only catalog inspection. No DDL, DML, migration, Auth, RLS, secret, or deployment changes.**

## Scope and method

Captured from the existing Supabase project `oliyosohbvroweyywzhf` using read-only PostgreSQL catalog and information-schema SELECT queries on 2026-12-09 (UTC). PostgreSQL server version reported by the project: **17.12**.

This is a structural inventory, not a full logical/physical backup. It does not include row data, storage objects, Auth users, Vault secret values, external integrations, or a complete privilege-by-privilege export. The JSON catalog response was too large for a single conversational result, so the verified compact inventory below records aggregate facts and the relevant table/column findings. A reproducible full export must be captured separately in a controlled backup workflow before any recovery rehearsal.

## Verified structural findings

- **32 base tables** exist across the inspected `public` and `private` schemas.
- Every one of those 32 tables has RLS enabled.
- **None** of those 32 tables has FORCE ROW LEVEL SECURITY enabled.
- **No table** in either inspected schema contains a `workspace_id` column.
- There is no `public.workspaces` or `private.workspaces` table in the inspected table inventory.
- Existing tenant-independent direction access is represented by `private.direction_memberships` and `private.user_roles`.
- **9 non-internal triggers** and **6 functions** were found in the inspected `public` and `private` schemas.
- Installed extensions reported: `pg_stat_statements`, `pgcrypto`, `plpgsql`, `supabase_vault`, `uuid-ossp`.

## CRM and operational ownership shape

- `public.accounts` and `public.contacts` have no `workspace_id` or `direction_id`.
- Direction-scoped operational tables such as `leads`, `opportunities`, `activities`, `tasks`, `touchpoints`, and `delivery_projects` have `direction_id`, but no `workspace_id`.
- CRM child references point to the global `accounts`/`contacts` tables; the current foreign keys do not encode a workspace boundary.
- Personal financial tables (`user_financial_profiles`, `user_financial_instruments`, `user_tax_scenarios`, and `user_affiliate_payout_profiles`) use user/direction ownership columns, not workspace ownership. Keep these user-scoped unless a separately reviewed product requirement changes that boundary.

## Affiliate ownership shape

The following existing affiliate tables have direction ownership but no workspace ownership:

- `affiliate_advertisers`
- `affiliate_applications`
- `affiliate_campaigns`
- `affiliate_clicks`
- `affiliate_commissions`
- `affiliate_content`
- `affiliate_conversions`
- `affiliate_expenses`
- `affiliate_networks`
- `affiliate_offers`
- `affiliate_payout_routes`
- `affiliate_payouts`
- `affiliate_programs`
- `affiliate_tracking_links`

Specific postback compatibility facts confirmed in the same inventory:

- `affiliate_clicks` has `direction_id`, campaign/offer IDs, `click_ref`, and attribution metadata; it has no `workspace_id`.
- `affiliate_conversions` has `direction_id`, campaign/offer/click IDs, `external_conversion_id`, `source`, amount, currency, status; it has no `workspace_id`.
- `affiliate_commissions` has `direction_id`, `conversion_id`, offer and financial fields; it has no `workspace_id`.
- No production table named `affiliate_provider_event_receipts` appeared in the inventory.
- The workspace-aware atomic postback SQL draft therefore cannot pass its required-column preflight against this Production schema.

## Migration recovery implications

This inventory strengthens the earlier migration-provenance finding: the current Production schema is not merely missing a few workspace columns. The foundational workspace relation and workspace ownership columns are absent across the inspected application schemas, while the application drafts and contracts assume a workspace-aware target model.

Consequently:

1. Do not apply the workspace-aware CRM, affiliate click, or affiliate postback SQL drafts to Production.
2. Do not create placeholder migration files or mark missing migration versions as applied.
3. Recover the original migration source/export or create a reviewed, complete schema baseline from a separately captured catalog snapshot and verified source history.
4. Rehearse any reconciliation only in a disposable PostgreSQL 17 database/isolated Supabase branch after the source schema, data assumptions, policies, grants, functions, and triggers are reconciled.
5. Preserve the existing Production migration ledger; do not reset or rewrite it as a shortcut.

## Limits and follow-up evidence required

The read-only inventory establishes table/column/constraint/index/RLS metadata for the inspected schemas, plus function/trigger counts and extension names. It is **not yet** a full recovery-grade schema artifact. Before proposing a baseline, capture and review:

- exact table DDL, including defaults, generated/identity columns, collations, partitioning and ownership;
- all constraints and index definitions, including invalid/not-ready index state;
- policies, grants, default privileges, role memberships and function execute privileges;
- complete function/procedure definitions and trigger definitions;
- views, materialized views, sequences, enum/domain/composite types, schemas, extensions and publication settings;
- migration ledger rows and a verified source-to-ledger mapping;
- data volume and integrity checks needed for a safe rehearsal (without exporting sensitive row contents into Git).

**Release posture remains NO-GO** for workspace-aware Production cutover until migration provenance is recovered and the target schema is reconciled in isolation. This inventory does not authorize or perform a Production change.

## Additional recovery metadata check — 2026-12-09

A second read-only catalog query extended the structural inventory:

- **126 indexes** were found across the inspected application schemas; all reported `indisvalid=true` and `indisready=true` at capture time.
- No views or materialized views were returned in `public`/`private`.
- No sequences were returned in `public`/`private`.
- No publication-table membership was returned by the catalog query.
- No custom enum or domain types were returned; the earlier composite-type listing consists of PostgreSQL table row types.
- Current table-grant summary reports `authenticated` and `service_role` privileges across 30 tables; no current `anon` table grants appeared in that summary. RLS policies remain the row-access enforcement layer and must be exported exactly before any baseline/reconciliation.

### Default-privilege risk requiring separate review

The catalog reports broad default privileges in schema `public` for both object creators `postgres` and `supabase_admin`:

- future tables: `anon`, `authenticated`, and `service_role` are included in ACL entries with all table privileges;
- future functions: the same roles are included with EXECUTE;
- future sequences: the same roles are included with sequence privileges.

This does **not** mean current anonymous users have table access: the current table-grant summary did not show current `anon` grants. It does mean future objects created by those owners may inherit broad grants unless explicitly revoked or the default ACLs are changed. Treat this as a security review item for new schema objects. No default privileges or grants were modified.

These are catalog-level findings only. The exact ACL semantics, role inheritance, object ownership and effective privilege checks must be included in the recovery-grade export and reviewed before a migration baseline is proposed.
