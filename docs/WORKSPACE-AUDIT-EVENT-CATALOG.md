# Workspace audit event catalog and producer map

**Status:** implementation specification; no live triggers or migrations.  
**Branch:** `feature/tenant-data-mapping`  
**Security boundary:** the workspace-facing redacted feed only. Existing `public.audit_log` remains platform/admin-only.

## 1. Producer rules

1. A producer must be a reviewed database trigger or trusted RPC. Browser clients never insert audit events directly.
2. Derive `workspace_id` from the persisted source row or trusted membership record. Never accept a client-supplied workspace ID as proof of ownership.
3. Do not install a producer on a source table until that table has a validated `workspace_id`, active RLS, and workspace-safe parent/child foreign keys.
4. Emit only a fixed event type from the allowlist below. Unknown event types must fail closed.
5. Store only the redacted columns in `workspace_audit_events`; do not copy `audit_log.metadata`, notes, descriptions, email, phone, tax data, payout instrument data, access tokens or arbitrary before/after JSON.
6. For amount changes, emit only the minimum amount/currency delta needed by finance roles. Do not expose finance events to operations roles.
7. No-op updates must not emit events. Prefer field-specific comparisons over serializing whole rows.
8. The event write must be in the same database transaction as the source mutation, so rollback removes both.
9. Security events are owner/admin only. Membership changes must be recorded by a trusted producer after the membership operation is validated.
10. Event producers must use fixed `search_path`, least-privilege ownership, explicit EXECUTE grants and tests for RLS bypass behavior.

## 2. Event taxonomy

The event type is a closed allowlist. Domain is also fixed to `operations`, `finance`, or `security`.

| Domain | Event type | Candidate source | Allowed event payload |
|---|---|---|---|
| operations | `account.created`, `account.updated` | `accounts` | entity ID; approved status delta only |
| operations | `contact.created`, `contact.updated` | `contacts` | entity ID; approved status delta only |
| operations | `lead.created`, `lead.updated` | `leads` | entity ID; approved status delta only |
| operations | `opportunity.created`, `opportunity.updated` | `opportunities` | entity ID; status delta; no deal notes |
| operations | `task.created`, `task.updated` | `tasks` | entity ID; status delta; no task description |
| operations | `activity.created`, `activity.updated` | `activities` | entity ID; status delta; no activity notes |
| operations | `delivery_project.created`, `delivery_project.updated` | `delivery_projects` | entity ID; status delta; no project notes |
| operations | `touchpoint.created` | `touchpoints` | entity ID; no contact details or free-form content |
| operations | `affiliate_campaign.created`, `affiliate_campaign.updated` | affiliate campaign table | entity ID; approved status delta only |
| operations | `affiliate_conversion.recorded` | affiliate conversion table | entity ID; no click identifiers or personal data |
| finance | `commission.status_changed` | `affiliate_commissions` | entity ID; status delta; amount/currency only when required |
| finance | `payout.status_changed` | `affiliate_payouts` | entity ID; status delta; amount/currency only |
| finance | `expense.status_changed` | `affiliate_expenses` | entity ID; status delta; amount/currency only |
| security | `member.invited`, `member.activated` | `private.workspace_memberships` | subject user ID; role/status delta; no email or invite token |
| security | `member.role_changed` | `private.workspace_memberships` | subject user ID; old/new role |
| security | `member.suspended`, `member.reactivated` | `private.workspace_memberships` | subject user ID; status delta |
| security | `data.exported` | trusted export RPC/job | actor ID; export event type; request ID; no exported content |

**Important:** this table records candidate source relations already identified in schema reviews, not confirmation that every source is workspace-safe. Exact source column names and status/amount fields must be re-verified immediately before writing each producer. No trigger is authorized by this catalog alone.

## 3. Producer readiness by source

| Source group | Current evidence | Readiness |
|---|---|---|
| CRM: accounts, contacts | Existing rows and ownership relationships were audited; no `workspace_id` columns | G23 disposable producer contract prepared; still blocked on workspace migration and validated ownership mapping |
| Sales: leads, opportunities | Existing tables and hooks are known; no `workspace_id` columns | Blocked on workspace migration and relational constraints |
| Operations: tasks, activities, delivery_projects | Existing tables and hooks are known; no `workspace_id` columns | Blocked on workspace migration and relational constraints |
| Operations: touchpoints | Table has RLS; no active React hook/component found in audit; no `workspace_id` | Blocked; first add tenant mapping and application access contract |
| Affiliate campaigns/conversions | Affiliate reference/event tables have direction-based policies; legacy ownership is not established for all records | Blocked; do not expose restricted legacy records by inference |
| Finance: commissions, payouts, expenses | Tables have direction-based policies, no tenant columns; commission-to-payout link uses explicit `payout_id` | Blocked on workspace ownership and finance RLS |
| Membership/security | Workspace membership model exists only in draft, not live Supabase | Blocked until identity schema is safely applied |

## 4. Role routing

- `operations`: owner, admin, manager, analyst.
- `finance`: owner, admin, finance_viewer.
- `security`: owner, admin.
- `operator`: no audit feed access.
- Suspended/invited memberships: no access.
- Platform support: no automatic access.

The RLS policy is the authorization boundary. UI filtering is not a substitute.

## 5. Implementation order

1. Complete source ownership and workspace relational mapping for CRM/sales/operations.
2. Apply and test the workspace identity schema only in an isolated non-production database.
3. Add one producer at a time, beginning with low-risk operations status changes.
4. Add finance producers only after finance RLS, explicit payout relationships and redaction tests pass.
5. Add membership/security producers only after the membership write path is finalized.
6. Add the read-only UI only after the feed table and RLS contract are live and verified.
7. Run cross-workspace, role, revoked-membership, rollback, no-op update, and sensitive-field exclusion tests for each producer.

## 6. Explicitly excluded

- Historical backfill from `audit_log` without verified workspace ownership.
- Public/anonymous audit access.
- Browser-originated audit inserts.
- Raw JSON metadata, arbitrary text, PII, credentials, tax or payment-instrument details.
- Cross-currency aggregation or inferred payout matching.
- Support impersonation or standing support access.

## 7. Acceptance criteria

- Every emitted event has a valid closed event type and domain.
- Workspace is derived from the source record by trusted server-side code.
- A source row cannot emit an event into another workspace.
- Browser role has SELECT only, with RLS filtering by current active membership.
- Role matrix and immediate revocation tests pass.
- Rollback and no-op update behavior are tested.
- Sensitive fields are absent from the workspace event row.
- Live Supabase remains unchanged until a separately approved isolated migration path exists.


## 8. G23 CRM producer contract

See \`docs/CRM-AUDIT-PRODUCER-G23.md\` and \`docs/WORKSPACE-AUDIT-PRODUCER-COVERAGE-G23.md\`.

- Accounts and contacts have a disposable PostgreSQL 17 trigger contract only.
- The contract derives workspace from the persisted row, keeps workspace immutable, and uses a composite contact/account FK.
- Only entity identity and allowlisted status deltas are recorded. Names, email, phone, address, notes and raw payloads are excluded.
- PII-only edits emit a redacted event; no-op updates emit none.
- An audit insert failure aborts the source mutation.
- The fixture checks cross-workspace read denial, suspended-member denial on the next query, no browser audit writes, fixed empty search_path and trusted fixture owner.
- No live Supabase producer is attached. Staging still must validate actual CRM columns, trigger ownership, RLS/FORCE RLS, ACLs and fresh-transaction revocation.


## 9. G24 Sales producer contract

See `docs/SALES-AUDIT-PRODUCER-G24.md` and `docs/WORKSPACE-AUDIT-PRODUCER-COVERAGE-G24.md`.

- Leads and opportunities have a disposable PostgreSQL 17 producer contract only.
- Event payload is restricted to entity identity and status/stage transitions; deal amounts, currencies, titles, sources, scores, probabilities, close dates and notes are excluded.
- Account/contact composite FKs enforce same-workspace references; workspace ownership is immutable.
- Private-field-only edits produce a redacted event; no-op updates produce none.
- No live Supabase trigger is attached; staging owner/RLS/revocation/failure-injection checks remain release gates.


## 10. G25 Operations producer contract

See `docs/OPERATIONS-AUDIT-PRODUCER-G25.md` and `docs/WORKSPACE-AUDIT-PRODUCER-COVERAGE-G25.md`.

- Tasks and delivery projects record only status transitions; activities record entity identity only.
- Task descriptions, activity subjects/details, project names/notes and all raw row data are excluded.
- Composite account/opportunity references are tenant-scoped; no-op suppression, membership RLS and browser write denial are covered by a disposable PostgreSQL 17 contract.
- No live Supabase triggers or migrations are applied.
