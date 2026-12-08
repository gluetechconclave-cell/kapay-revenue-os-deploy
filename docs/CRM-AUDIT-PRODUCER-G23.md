# G23 — CRM audit producer contract

**Status:** review-only producer contract and disposable PostgreSQL 17 tests. No live trigger or migration.  
**Branch:** \`feature/tenant-data-mapping\` · PR #11 remains Draft.  
**Scope:** \`accounts\` and \`contacts\` only.

## Decision

Add one trusted AFTER INSERT/UPDATE producer per CRM source table only after workspace identity, verified ownership backfill, \`workspace_id NOT NULL\`, composite parent keys and membership RLS are installed and tested in isolated staging. G23 does not authorize deployment.

## Event contract

| Source | Event | Payload |
|---|---|---|
| accounts | \`account.created\` | workspace, actor, entity ID, initial status |
| accounts | \`account.updated\` | workspace, actor, entity ID; status delta only if status changed |
| contacts | \`contact.created\` | workspace, actor, entity ID, initial status |
| contacts | \`contact.updated\` | workspace, actor, entity ID; status delta only if status changed |

- Workspace comes from \`NEW.workspace_id\`; no caller-supplied workspace argument exists.
- Actor comes from the authenticated database context (\`auth.uid()\`); it may be null for a separately approved trusted system job.
- Contact parent is constrained by \`(workspace_id, account_id) -> accounts(workspace_id,id)\`.
- Tenant ownership is immutable on UPDATE. Cross-workspace parent links fail at the composite FK.
- No-op updates emit no event. PII-only changes emit a redacted \`updated\` event without field values or status deltas.
- Event insert shares the source transaction. If audit insertion fails, the source write fails too.
- Browser roles may read the feed only through membership/domain RLS; they receive no INSERT/UPDATE/DELETE grant.
- Trigger is SECURITY DEFINER with fixed empty \`search_path\`; owner must be an explicitly trusted role whose RLS bypass behavior is verified. Never weaken FORCE RLS to make it work.

## Redaction boundary

The event row contains only workspace ID, actor ID, fixed domain/type, source table, entity ID, optional status before/after, and timestamp. It never contains account/contact names, email, phone, address, notes, raw JSON, request payloads, tokens, or arbitrary before/after snapshots.

PII-only edits remain auditable as an entity update, but the audit feed does not reveal which private field changed or its value. This is intentional.

## Test coverage

\`tests/crm-audit-producer-g23-contract.sql\` checks:

1. Account/contact create events and exact event count.
2. Allowlisted status delta on update.
3. PII-only update produces a redacted event.
4. No-op update emits no event.
5. Cross-workspace contact/account composite FK rejection.
6. Missing workspace rejection.
7. Audit failure rolls back the CRM source update.
8. Workspace A cannot read workspace B audit events.
9. Suspended member is denied on the next query.
10. Authenticated browser role cannot mutate audit feed.
11. SECURITY DEFINER, empty search_path and trusted fixture owner checks.

The PostgreSQL fixture is a contract model, not proof that the current Supabase schema has tenant columns or that production trigger ownership is correct.

## Release blockers

- Live Supabase has not installed workspace identity or CRM tenant columns; no producer may be attached there.
- CRM status values and source columns must be re-verified from the exact staging schema before adapting a producer.
- Existing CRM DELETE policy behavior remains separately constrained by the current platform-admin predicate.
- Real trigger owner/BYPASSRLS, FORCE RLS, function ACL and audit table grants must pass the G21/G22 preflight.
- Run two-user/two-workspace tests in isolated staging, including a fresh transaction after membership suspension.
- Audit UI remains disabled until feed schema, RLS, producers and browser tests are live and verified.

## Non-actions

No Supabase DDL/DML, migration, backfill, grants, triggers, secrets, feature flags, Cloudflare settings, deployment, paid resource or Production change.
