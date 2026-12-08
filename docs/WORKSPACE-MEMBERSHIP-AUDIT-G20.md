# G20 — Trusted membership audit event producers

**Status:** SQL trigger draft and disposable PostgreSQL contracts added to PR #11. Not installed in Supabase.
**Branch:** `feature/tenant-data-mapping`.

## Scope

G20 connects the G15 membership lifecycle to the redacted workspace audit read model. It adds only membership/invitation security event producers. It does not yet add CRM, sales, operations or finance event producers.

## Producers

1. `private.workspace_invitations`:
   - INSERT → `member.invited`
   - pending → revoked → `member.invitation_revoked`
   - actor is taken from `created_by` / `revoked_by`
   - invitation email and token digest are never copied.

2. `private.workspace_memberships`:
   - INSERT → `member.activated`
   - role delta → `member.role_changed`
   - active → suspended → `member.suspended`
   - suspended → active → `member.reactivated`
   - invited → active → `member.activated`
   - actor is derived from `auth.uid()`, falling back to the subject only for trusted signup provisioning.
   - role deltas use the explicit `role_before` / `role_after` columns; status deltas use `status_before` / `status_after`.

No-op updates do not emit events. All event writes occur in the same database transaction as the membership/invitation mutation, so rollback removes both.

## Data minimization

- No invitation email, raw token, token digest, free-form reason, notes, raw JSON or IP is written to the workspace feed.
- Invitation records are represented only by entity table and invitation UUID.
- Membership records use the subject Auth UUID as the entity reference; the UI does not display actor/subject IDs.
- Security-domain RLS remains owner/admin only.
- The private `workspace_membership_audit` remains the internal detailed append-only lifecycle ledger; the workspace feed is a separate redacted read model.

## Privilege model

Trigger functions are SECURITY DEFINER with an empty search_path and schema-qualified references. They are not executable by browser roles. The functions must be owned by a trusted migration role that can append to `workspace_audit_events` despite FORCE RLS (Supabase `postgres`/BYPASSRLS in the isolated test model). Browser roles receive no event-table INSERT/UPDATE/DELETE grants or policies.

Before staging, verify actual function owner and `rolbypassrls` on the target database. Do not silently change ownership or weaken FORCE RLS to make a trigger pass.

## Tests

G20 is included by `tests/workspace-membership-lifecycle-g15-contract.sql` and runs against disposable PostgreSQL 17. It checks:

- signup and invite-accept activation events;
- invitation create/revoke events without email/token fields;
- role-change, suspension and reactivation events;
- no-op update emits no event;
- source mutation rollback also rolls back its audit event;
- existing private audit ledger remains append-only and inaccessible to browser roles.

## Release boundary

- SQL remains under `docs/sql/`, not `supabase/migrations/`.
- No event producer has been installed in Supabase.
- Only membership security events are covered; operational/finance producer coverage remains blocked on tenant ownership migrations and source-specific redaction reviews.
- The G19 audit UI remains feature-flagged off. Even after membership producers are staged, it must not be presented as a complete audit trail until all required producer domains are verified.
- No live Supabase, Production, Cloudflare, secrets, DNS or paid service changes were made.
