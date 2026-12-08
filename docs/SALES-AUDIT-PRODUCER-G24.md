# G24 — Sales audit producer contract (review-only)

**Scope:** `public.leads` and `public.opportunities`.  
**Status:** disposable PostgreSQL 17 contract; no live trigger or migration.  
**Branch:** `feature/tenant-data-mapping`; PR #11 remains Draft.

## Event allowlist

| Source | Event | Permitted delta |
|---|---|---|
| leads | `lead.created`, `lead.updated` | entity reference and status transition |
| opportunities | `opportunity.created`, `opportunity.updated` | entity reference and stage transition |

Workspace is read from the persisted source row. Actor is `auth.uid()`. Tenant ownership is immutable. Parent account/contact references must resolve inside the same workspace through composite foreign keys. Unknown event types fail closed.

## Redaction

The audit feed does not store lead/deal titles, source, score, notes, amount, currency, probability, expected close date, contact details, raw JSON or arbitrary before/after snapshots. A private-field-only update is represented only as a generic redacted update. No-op updates emit no event. Amount/currency are excluded even from finance feed: this stage is operations-domain sales activity, not a finance ledger.

## Atomicity and access

The source mutation and audit insert execute in one transaction; audit failure aborts the source write. Browser clients have no audit INSERT/UPDATE/DELETE grants. Read access requires active workspace membership. Suspended members are denied on the next statement. Producer functions require SECURITY DEFINER, fixed empty search_path and a trusted owner; verify actual owner/BYPASSRLS and FORCE RLS behavior before staging.

## Contract coverage

`tests/sales-audit-producer-g24-contract.sql` checks lead/opportunity create and update events, status/stage deltas, commercial-field redaction, private-field-only update, no-op suppression, composite account/contact isolation, immutable workspace ownership, missing workspace rejection, cross-workspace audit read denial, membership suspension, browser write denial, and trigger hardening.

## Release gates

- Live Supabase still lacks workspace identity and `workspace_id` columns; do not attach triggers.
- Re-verify exact staging columns, status/stage constraints, table owners, RLS/FORCE RLS and trigger owner privileges.
- Add fresh-transaction membership revocation and audit-write-failure rollback tests in isolated staging.
- Preserve legacy DELETE authorization; this contract grants no DELETE path.
- No live DDL/DML, backfill, grants, secrets, deployments, feature-flag changes or Production actions.
