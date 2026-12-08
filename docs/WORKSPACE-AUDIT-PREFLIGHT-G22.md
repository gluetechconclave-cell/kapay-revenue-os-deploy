# G22 — audit preflight verification and producer isolation contracts

**State:** disposable PostgreSQL contracts and implementation blueprint only. No Supabase migration or live producer is installed.

## 1. G21 preflight contract

Added `tests/workspace-audit-producer-preflight-g22-contract.sql`. It runs the exact G21 catalog preflight twice inside a rollback-only PostgreSQL transaction:

1. With expected relations absent — verifies missing schema is reported without dereferencing missing relations.
2. With a fixture containing the audit feed, membership/invitation sources, FORCE RLS, browser grants, four G20 trigger names and hardened functions.

A negative-control trigger function has SECURITY DEFINER, an owner without BYPASSRLS and a non-empty search_path. Assertions verify the four safe functions have SECURITY DEFINER, a BYPASSRLS owner and fixed empty search_path; detect the unsafe fixture; verify RLS/FORCE RLS, browser write restrictions and absence of sensitive invitation/raw-payload columns.

The SQL runs only in disposable PostgreSQL 17 CI and ends with ROLLBACK.

## 2. Isolation and revocation test scope

G20 already exercises transactional membership/invitation producers, no-op suppression and rollback. Existing workspace audit access contracts cover role/domain visibility. Remaining staging gate:

| Scenario | Expected result | Status |
|---|---|---|
| Workspace A member queries A events | Only role-permitted A events | Existing role/domain contract |
| Workspace A owner queries B events | Zero rows; explicitly asserted by workspace ID | G22 extension to existing two-workspace access contract |
| Suspended member queries after status change | Zero rows on the next query | G22 extension to existing revocation assertion; same transaction, next statement (fresh transaction staging test remains pending) |
| Operator reads security/finance domains | Denied | Strengthen DB-level assertion |
| Finance viewer reads operations events | Denied | Existing role/domain contract |
| Browser submits arbitrary workspace for event | No browser producer/write path | G20 trigger model |
| No-op source update | No event | G20 contract |
| Source transaction rolls back | Event rolls back | G20 contract |

The existing access contract already creates two workspaces and distinct users, inserts events in both, and checks role/domain visibility through the SQL RLS policy. G22 adds explicit negative assertions that a workspace A owner cannot see workspace B event IDs and that a suspended workspace A member cannot see either workspace's events on the next query. A separate fresh-transaction staging test remains required before enablement.

## 3. CRM/operations producer sequence

Still blocked until tenant columns, composite FKs and RLS are staged:
- CRM accounts/contacts: created/updated; IDs only, no contact details.
- Sales leads/opportunities: created/updated/status changed; no notes or unapproved financial deltas.
- Tasks/activities/delivery projects: created/updated/status changed; no descriptions or raw snapshots.
- Touchpoints: created only after all referenced CRM entities are proven in the same workspace.

Each producer derives workspace from the persisted row, rejects missing/ambiguous ownership, uses fixed changed-field allowlists, suppresses no-op events and writes in the same transaction. Audit insertion failure must roll back the source mutation.

## 4. Release gates and non-actions

- G22 preflight positive/negative fixture passes PostgreSQL 17.
- Explicit two-workspace RLS and fresh-transaction revocation tests pass.
- CRM/operations producers are added only after isolated staging tenant schema is verified.
- Audit UI flag remains off until staging tests pass.
- No Supabase live DDL/DML, migration, grants, triggers, backfill, secrets, Cloudflare configuration, deployment or paid resource changed. PR #11 remains Draft/open/unmerged.
