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
| Workspace A member queries B events | Zero rows | Explicit two-workspace assertion still required |
| Suspended/revoked member starts a fresh request | Access denied immediately | Explicit fresh-transaction assertion still required |
| Operator reads security/finance domains | Denied | Strengthen DB-level assertion |
| Finance viewer reads operations events | Denied | Existing role/domain contract |
| Browser submits arbitrary workspace for event | No browser producer/write path | G20 trigger model |
| No-op source update | No event | G20 contract |
| Source transaction rolls back | Event rolls back | G20 contract |

A two-workspace contract must create distinct users/workspaces, insert redacted events in both, set auth.uid per user and assert the actual SQL RLS policy. After suspending/revoking membership, begin a fresh transaction and assert the next query returns no events.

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
