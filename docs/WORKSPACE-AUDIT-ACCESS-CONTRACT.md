# Workspace-scoped audit events — access contract

**Status:** design and SQL review draft only; not a live migration.  
**Branch:** feature/tenant-data-mapping

## Decision: separate security domains, not duplicate raw audit data

- Keep existing public.audit_log as the platform/admin-only ledger. It has no workspace_id, its current RLS is admin-only, and its historical rows cannot safely be assigned to tenants by inference.
- Add a distinct public.workspace_audit_events read model for future workspace-visible events. This is intentionally a separate security boundary, not a second copy of raw audit rows.
- The workspace feed stores only a fixed, redacted set of fields: workspace, actor/subject IDs, event domain/type, entity reference, status delta, amount delta, currency, request ID and timestamp. No free-form notes, raw JSON before/after, tax details, payment instrument details, email, phone or credentials.
- Event producers must be reviewed database triggers/RPCs. They must derive workspace ownership from the source row and must not trust a workspace ID supplied by a browser client.

## Read permission matrix

| Active workspace role | Operations events | Finance events | Security/membership events | Writes/deletes |
|---|---:|---:|---:|---:|
| Owner | Read | Read | Read | None via browser |
| Admin | Read | Read | Read | None via browser |
| Manager | Read | No | No | None via browser |
| Analyst | Read | No | No | None via browser |
| Finance viewer | No | Read | No | None via browser |
| Operator | No | No | No | None via browser |

Platform support is not a workspace role and receives no automatic access through this policy. Any support access requires a separate, time-bound, reason-coded and audited mechanism.

## Database enforcement

- private.can_read_workspace_audit(workspace_id,event_domain) checks the current auth.uid(), active membership and role from private.workspace_memberships on every query.
- workspace_audit_events has RLS enabled and forced. Authenticated users receive SELECT only; no INSERT/UPDATE/DELETE grants or policies.
- Membership revocation takes effect without JWT refresh. The workspace selector or a client-supplied role is never an authorization source.
- security events are limited to owner/admin. Manager/analyst see only operations; finance_viewer sees only finance.
- The table's fixed columns are a data-minimization boundary. Event writers must populate only reviewed fields; no arbitrary metadata column is included.

## Validation

tests/workspace-audit-access-contract.sql runs against ephemeral PostgreSQL in CI. It checks owner/admin, manager, analyst, finance_viewer, operator, suspended membership and a second workspace; verifies no cross-workspace reads, no browser mutation privileges and immediate revocation.

This contract validates the policy model, not a live Supabase migration. Before any application: verify the exact owner/privileges of private helpers, trigger writer privileges, source-table workspace composite FKs, event redaction and SECURITY DEFINER search paths on a disposable Supabase project. Do not backfill historical audit_log rows without explicit ownership evidence. Production application and tenant-facing UI remain separately approval-gated.
