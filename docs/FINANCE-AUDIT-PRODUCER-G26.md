# G26 — finance audit producer contract (review-only)

## Scope
Disposable PostgreSQL 17 contract for affiliate commissions, payouts and expenses. This is a contract model only, not a migration and not a live trigger.

## Live schema findings (read-only Supabase catalog)
- These tables currently have direction-based ownership, not workspace tenant ownership.
- Commissions store amount, currency, status, payout dates, external reference, notes and payout link. The payout link is nullable and references payout by ID only.
- Payouts store amount, currency, payout reference, payment method, status, timestamps and notes.
- Expenses store amount, currency, description, date, status and optional creator.
- All three have RLS enabled but not FORCE RLS. They lack tenant-safe composite workspace keys.
- Personal payout profiles are user-owned and link to personal financial instruments. They are excluded from workspace finance audit and remain user-scoped.
- Do not infer workspace ownership from direction or user IDs.

## Event contract
- commission.created / commission.status_changed
- payout.created / payout.status_changed
- expense.created / expense.status_changed
- Event rows contain workspace, actor, source table, entity ID, event type and status transition only.
- Exclude amounts, currencies, payout/commission references, payment methods, tax/payment instruments, external references, descriptions, notes, dates and raw JSON.
- No-op and non-status financial-field edits emit no additional lifecycle event.
- No DELETE producer: financial history is retained; reversals use explicit status/adjustment workflows.

## Access model
- Active owner/admin: finance audit read and finance source writes.
- Active finance_viewer: redacted finance audit read only. No raw commission, payout or expense rows, no payment metadata, and no ledger/payout mutation.
- manager/analyst: operations audit only; no finance feed.
- operator, invited and suspended memberships: no finance feed.
- Personal payout profiles/instruments remain visible only to their owning user.
- Browser cannot directly write audit events. Trigger functions use SECURITY DEFINER with fixed empty search_path.

## Verification
The G26 test runs in a disposable PostgreSQL 17 transaction and ends in ROLLBACK. It tests redaction, audit-only finance_viewer access, workspace isolation, personal payout-profile privacy, membership suspension, a composite commission-to-payout workspace FK, suppression of money-only edits, trigger hardening and audit-failure rollback.

## Release blockers
1. Add explicit workspace ownership and composite tenant keys only after schema/provenance review and approved staging migration.
2. Review historical legacy mapping; no ownership inferred.
3. Resolve commission-to-payout relationship with workspace-safe composite FK and currency-consistency rules.
4. Validate actual trigger owner/BYPASSRLS, RLS/FORCE RLS, ACLs and fresh-transaction revocation in isolated staging.
5. The earlier direction-scoped finance trigger draft is superseded for tenant-facing use: it records monetary deltas in generic metadata and lacks workspace isolation.
6. Keep finance audit UI disabled until tenant ownership and event producers are live and independently verified.

No Supabase DDL/DML, triggers, grants, backfill, secrets, deployment, payout action or Production setting is changed by G26.
