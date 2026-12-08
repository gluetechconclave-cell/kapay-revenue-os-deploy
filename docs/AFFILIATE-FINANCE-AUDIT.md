# Affiliate finance audit trail — design and rollout gate

## Read-only Production findings (2026-12-07)
- Reuse candidate exists: `public.audit_log`.
- Columns: identity `id`, nullable `direction_id`, nullable `actor_id`, required `entity_table` and `action`, nullable `entity_id`, `changed_at` defaulting to `now()`, and `metadata` defaulting to an empty JSON object.
- RLS is enabled; FORCE RLS is not enabled.
- Existing authenticated SELECT policy is admin-only (`private.is_admin()`). There is no policy granting ordinary workspace members access.
- The table has authenticated table-level privileges, but RLS still limits visible/insertable rows. No trigger currently captures changes to affiliate commissions or payouts.
- No application status editor for affiliate commissions or payouts was found in the React monetization workspace; current UI reads and reports these records. Database triggers are therefore the correct eventual capture point, not a client-side event handler.

## Proposed first iteration
Reuse `public.audit_log`, not a second parallel audit table. A draft trigger function records INSERT/DELETE and relevant UPDATE events on:
- `affiliate_commissions`: status, amount, currency, expected payout date, paid timestamp, payout link
- `affiliate_payouts`: status, amount, currency, requested timestamp, paid timestamp

Each event records the entity, direction, authenticated actor when available, action, UTC database timestamp and only the changed financial fields (before/after). It deliberately excludes free-form notes and payment method details. No-op updates are not logged.

## Access and tenant boundary
- Current audit-log visibility remains administrator-only. Do not expose it through the React app.
- The current table has no `workspace_id`; direction_id is not a tenant boundary. The draft must not be treated as workspace-safe.
- A workspace-visible audit trail requires an explicit decision on workspace ownership, membership roles, RLS and historical rows. Additive workspace scoping must be part of the tenant migration and validated with composite ownership constraints before UI exposure.
- Personal payout instruments and tax/financial profile data remain user-private and must never be copied into this event metadata.

## Required validation before any live apply
1. Apply only to a disposable Supabase project after the workspace schema contract is validated.
2. Verify trigger function owner and privileges can insert into `public.audit_log` under SECURITY DEFINER; fixed empty search_path and fully qualified object references are required.
3. Test authenticated user changes, service-role changes (actor may be null), insert, status update, financial field update, delete, no-op update and transaction rollback.
4. Confirm ordinary authenticated users cannot read or mutate audit rows through the Data API, while the existing admin SELECT policy continues to work.
5. Verify metadata excludes notes, payment method, payout instrument, tax identifiers and secrets.
6. Run Supabase security advisors and the full tenant/RLS contract suite.
7. Production migration, tenant-facing audit UI and any status editing remain separately gated by explicit approval.

## Automated isolated contract

- `tests/affiliate-finance-audit-contract.sql` executes the review-draft trigger SQL against ephemeral PostgreSQL 17 in GitHub Actions.
- It covers commission and payout INSERT/UPDATE/DELETE, status and amount deltas, no-op UPDATE suppression, transaction rollback, authenticated actor capture, and exclusion of notes/payment-method details.
- It also verifies ordinary authenticated users cannot read or directly mutate audit rows while the simulated admin policy can read them.
- The test is wired into the existing tenant RLS workflow for both pushes and pull requests. It does not connect to Supabase and the entire fixture rolls back.
- Passing CI validates the draft against this isolated model only; it does not replace a disposable Supabase integration test or authorize a Production apply.

## Workspace-facing audit boundary

The platform ledger and workspace audit feed are separate security domains:

- Existing public.audit_log remains admin-only and is not exposed to workspace members because historical rows have no verified workspace ownership.
- Future workspace-facing events use the redacted public.workspace_audit_events design in WORKSPACE-AUDIT-ACCESS-CONTRACT.md and docs/sql/WORKSPACE-AUDIT-EVENTS-DRAFT.sql.
- Finance audit summaries are exposed only to active owner/admin/finance_viewer roles under the proposed matrix. Managers and analysts see operational events only; operators receive no audit feed.
- No historical audit_log backfill or direct browser mutation is permitted by this design.

## Current status

- SQL remains a review draft only; it is not in `supabase/migrations/` and has not been applied to Supabase.
- The isolated PostgreSQL 17 audit contract passed in GitHub Actions: push run `47821394868` and pull-request run `47821404737`.
- No Production schema, trigger, policy, grant or data was changed.
- The isolated contract does not replace an integration test on a disposable Supabase project; that remains a rollout gate.
