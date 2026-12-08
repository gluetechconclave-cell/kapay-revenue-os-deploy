# G22 — audit preflight verification and producer isolation contracts

**State:** disposable PostgreSQL contracts and implementation blueprint only. No Supabase migration or live producer is installed.

## 1. G21 preflight contract

Added `tests/workspace-audit-producer-preflight-g22-contract.sql`. It runs the exact G21 catalog preflight twice inside a rollback-only PostgreSQL transaction:

1. With the expected relations absent — verifies the inspection path can report a not-yet-installed schema without dereferencing missing relations.
2. With a fixture containing the audit feed, membership and invitation sources, FORCE RLS, browser grants, four expected G20 trigger names and hardened trigger functions.

The fixture also adds a deliberately unsafe negative-control trigger function:
- `SECURITY DEFINER` owner without `BYPASSRLS`;
- non-empty `search_path`.

The assertions verify that the four safe producer triggers have SECURITY DEFINER, a BYPASSRLS owner and fixed empty search_path; that the negative control is distinguishable; that RLS/FORCE RLS are enabled; that browser roles have no feed write access; and that the workspace feed does not contain invitation credentials or raw payload fields.

The SQL runs only in disposable PostgreSQL 17 CI and ends with ROLLBACK. It is not a production diagnostic command.

## 2. Isolation and revocation test scope

G20 already exercises transactional membership/invitation producers, no-op suppression and rollback of emitted events. Existing workspace audit access contracts exercise role/domain visibility. G22 records the additional release tests required before staging enablement:

| Scenario | Expected result | Status |
|---|---|---|
| Workspace A member queries A operations events | Only A events allowed by role | Existing role/domain contract; retain |
| Workspace A member queries B events | Zero rows | Must be explicit in audit access contract |
| Suspended or revoked member reads next request | Denied immediately by database membership check | Must be explicit in audit access contract |
| Operator reads security/finance audit domains | Denied | Existing permission matrix; strengthen database-level assertion |
| Finance viewer reads operations events | Denied | Existing role/domain contract; retain |
| Audit event insert with caller-supplied workspace B | Not exposed to browser; trusted producer derives from source row | G20 trigger model |
| Membership update with no field change | No event | G20 contract |
| Source mutation rolls back | Audit event rolls back | G20 contract |

A two-workspace access contract must use distinct users and workspace IDs, insert redacted events in both workspaces, set `auth.uid()` per session, and assert the role/domain matrix from the SQL RLS policy — not merely from React state. It must also suspend/revoke the membership, start a fresh transaction, and assert that the next query returns no events. No client-supplied workspace identifier may be trusted for event creation.

## 3. Producer implementation sequence

CRM/operations event producers remain blocked until their tenant schema is staged and verified. The implementation should be split into separate source-owned trigger functions:
- CRM: accounts and contacts — created/updated; entity IDs only; no contact details.
- Sales: leads and opportunities — created/updated/status changed; no free-form notes or unapproved monetary deltas.
- Delivery: tasks, activities and delivery projects — created/updated/status changed; no descriptions or payload snapshots.
- Touchpoints: created — only after all referenced CRM entities have the same workspace.

Every producer must derive workspace from the persisted row, reject missing or ambiguous ownership, use a fixed allowlist of changed fields, emit no event on no-op, and insert the audit event in the same transaction. Parent-child relationships must use tenant-safe composite keys. A failure to write the audit event must fail the source mutation rather than silently produce an incomplete trail.

## 4. Release gates

- G22 preflight fixture passes on PostgreSQL 17.
- Two-workspace RLS tests prove no cross-tenant visibility.
- Fresh-transaction tests prove immediate suspension/revocation.
- Negative tests prove unsafe function owner/search_path and excess browser grants are detected.
- CRM/operations producers are introduced only after tenant columns, composite FKs and RLS are installed in isolated staging.
- The audit UI feature flag remains off until staging read/write, redaction, role and revocation tests pass.

## 5. Non-actions

No Supabase live DDL/DML, migration, grants, triggers, backfill, secrets, Cloudflare configuration, deployment or paid resource changed. PR #11 remains Draft/open/unmerged.
