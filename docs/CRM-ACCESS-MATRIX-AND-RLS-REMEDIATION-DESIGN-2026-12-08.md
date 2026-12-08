# CRM access matrix and remediation design — 2026-12-08

## Status and safety boundary

**Design artifact only. Not an approved Production change.** This document translates the live read-only audit into a reviewable access contract. It does not modify schema, policies, data, Auth, secrets, Cloudflare configuration or deployments.

Target model: hybrid CRM with a reusable company directory and restricted personal/contact data. The application must fail closed until the association model is explicit and multi-user tests pass.

### Architecture correction — direction-first authorization

The initial workspace-association examples below are superseded by the subsequent `CRM-DEPENDENCY-AND-AUTHORIZATION-TOPOLOGY-AUDIT-2026-12-08.md`. The live application already has a direction authorization model: `private.direction_memberships`, `private.user_roles`, `private.has_direction_access(direction_id)`, `private.can_edit_direction(direction_id)` and `private.is_admin()`. Reuse these canonical role and membership sources; do not create parallel workspace role/membership tables or assume that workspace membership alone grants CRM PII access.

The current `accounts` and `contacts` tables still lack `direction_id` and `workspace_id`. Proposed `crm_account_directions(account_id, direction_id, ...)` and `crm_contact_directions(contact_id, direction_id, ...)` are explicit direction-grant association candidates, not live tables. Their exact keys, constraints, ownership metadata and policy semantics must be designed against the complete FK/consumer inventory before migration. A CRM record can be linked to several directions only through explicit grants. Operational foreign keys to an account/contact do not implicitly grant access to that CRM row.

## Verified live schema facts

Read-only inspection of the existing Supabase Production project found:

- `public.accounts`: `id`, `name`, `website`, `industry`, `company_size`, `country`, `city`, `notes`, `status`, `created_by`, timestamps.
- `public.contacts`: `id`, `account_id`, `full_name`, `email`, `phone`, `job_title`, `notes`, `created_by`, timestamps.
- Neither table currently has a `workspace_id` or `direction_id` column.
- The live SELECT policies `accounts_read_authenticated` and `contacts_read_authenticated` use only `auth.uid() IS NOT NULL`.
- Consequently, `accounts.notes` is also exposed to every authenticated user, not just company metadata; contacts expose name, email, phone, title and notes.
- The production policy metadata audit is not equivalent to exercising real JWTs from multiple users.

## Proposed access matrix

| Data class | Authenticated user without direction grant | Assigned direction member | Record creator / owner | Global admin (existing role) | User without an explicit grant |
|---|---|---|---|---|---|
| Company directory: name, website, industry, size, country, city | Deny by default | Read only through an explicit account-direction grant | No implicit access from creator status alone | Read subject to reviewed admin policy | Deny by default |
| Account notes and internal status | Deny | Read; edit only with `private.can_edit_direction(direction_id)` and explicit account-direction grant | No implicit access from creator status alone | Read/edit only under explicit admin policy | Deny |
| Contact name, email, phone, job title | Deny | Read only with explicit contact-direction grant; account grant inheritance requires a separate explicit product decision | No implicit access from creator status alone | Read only under explicit admin policy | Deny |
| Contact notes | Deny | Read/edit only with explicit contact-direction grant and direction write permission | No implicit access from creator status alone | Read/edit only under explicit admin policy | Deny |
| Account/contact creation | Deny | Create only with direction write permission and explicit grant creation | N/A | Explicit privileged workflow | Deny |
| Ownership or direction reassignment | Deny | Deny | Deny | Explicit privileged workflow only, audited | Deny |

### Important distinction

A company directory may be shared across directions only through explicit account-direction grants. Workspace availability is a separate boundary: if a direction is enabled in a workspace, that does not by itself establish CRM record or PII authorization. Account notes and contact PII remain protected by explicit direction grants. Do not infer contact access from `contacts.account_id` or an operational record's foreign key.

### Additional read-only integrity checks

- Current Production snapshot: 3 account rows and 3 contact rows; all 6 rows have non-NULL `created_by` values. This is only a current snapshot, not a guarantee for historical imports or future writes.
- The only direct CRM foreign key found is `contacts.account_id → accounts.id`. It links a contact to a company but does not establish workspace or direction authorization.

## Data-model gap that must be resolved before policy implementation

The current `accounts` and `contacts` tables have no workspace/direction ownership key. A policy cannot reliably enforce creator/owner/admin/assigned-direction access from the present columns alone.

Recommended direction-first model (names are proposals, not existing live objects):

1. Keep `accounts` as the company identity entity. Add an explicit account-to-direction association candidate such as `crm_account_directions(account_id, direction_id, created_by, created_at, ...)`.
2. Protect contacts separately with `crm_contact_directions(contact_id, direction_id, created_by, created_at, ...)`. Do not assume that an account-direction grant automatically grants access to all associated contact PII; inheritance, if desired, must be an explicit reviewed rule.
3. Reuse `private.direction_memberships`, `private.user_roles`, `private.has_direction_access(direction_id)`, `private.can_edit_direction(direction_id)` and `private.is_admin()`. Do not create parallel workspace membership or role tables.
4. Preserve creator/owner provenance. Current Production rows have populated `created_by`, but imported and future records must still be validated; creator status alone must not bypass current direction membership.
5. Validate same-direction relationships at the database boundary. Operational links to accounts/contacts, and existing `delivery_projects.offer_id` links, do not prove authorization or same-direction ownership.
6. If workspace-scoped visibility is required, compose it explicitly with a workspace-direction enablement relation; do not put one `workspace_id` on a direction-owned offer or treat workspace membership as a substitute for CRM direction grants.
7. Make explicit account/contact direction associations the source of truth for CRM RLS, not client-supplied identifiers or inferred foreign-key paths.

Before choosing association keys, constraints and legacy mapping rules, inspect all existing foreign keys, consumers, migrations and historical rows. Preserve current IDs and references and do not silently grant ownership.

## RLS contract to implement in a feature migration only

- Remove broad `auth.uid() IS NOT NULL` SELECT policies from the eventual release migration.
- Use a stable SECURITY DEFINER helper only where necessary to avoid recursive policy evaluation; pin `search_path`, fully qualify objects, revoke public/anon execution and grant execute narrowly.
- Read access requires `private.has_direction_access(direction_id)` plus an explicit account/contact direction grant. Workspace-direction availability, where applicable, is an additional boundary rather than a replacement for the direction grant.
- Write access additionally requires `private.can_edit_direction(direction_id)`.
- Admin behavior must reuse `private.is_admin()` and be explicitly tested; do not silently broaden the existing global admin role.
- INSERT must validate the actor's direction permission and that creator/owner fields are server-derived or match `auth.uid()`.
- UPDATE must prevent ordinary users from changing direction, creator, owner or authorization fields. Grant changes and ownership transfer must be separately audited privileged operations.
- DELETE should be denied by default for CRM records; use soft archive where product behavior requires it.
- Apply equivalent policies to association tables and any views/RPCs exposing CRM rows. Revoke unnecessary anon grants.

## Required automated tests

Use disposable PostgreSQL CI first, then a disposable Supabase Preview branch after its migration failure is diagnosed. Tests must run as distinct authenticated identities, not as postgres/service role.

1. User A with no direction grant cannot read account or contact records even when authenticated.
2. User A with an account-direction grant for D1 can read only the account fields allowed by policy; sensitive notes remain subject to the approved field/data-class rule.
3. User B assigned to direction D1 and explicitly granted contact access can read/update permitted D1 records but cannot read D2-only contacts.
4. A contact linked to an account by `account_id` is not visible without an explicit contact grant unless a documented, tested inheritance rule is approved.
5. Creator/owner status does not preserve access after direction membership is revoked, unless a separately approved transfer/retention policy says otherwise.
6. Global admin behavior is tested explicitly and cannot be confused with workspace admin scope.
7. Client-supplied workspace/direction IDs cannot forge ownership on INSERT.
8. UPDATE cannot reassign creator/owner/workspace/direction or broaden sharing.
9. NULL legacy creator/owner values fail closed until explicitly mapped.
10. Account notes, contact notes, email and phone are tested as protected fields, not just row visibility.
11. Views, RPCs, exports and search endpoints enforce the same visibility contract.
12. Query cancellation, pagination and cache invalidation do not leak rows after workspace switching.

## Migration and rollout gates

- [ ] Inspect existing CRM foreign keys, all consumers and all migrations on the current feature stack.
- [ ] Inventory legacy accounts/contacts, NULL creators, duplicate associations and ambiguous ownership.
- [ ] Confirm whether company directory sharing is direction-scoped and whether any workspace-direction enablement is an additional boundary.
- [ ] Approve the association schema and legacy mapping rules.
- [ ] Implement feature-only migration and RLS policies; do not apply to Production.
- [ ] Pass disposable PostgreSQL tests under multiple authenticated identities.
- [ ] Diagnose the existing Supabase development branch `MIGRATIONS_FAILED`; do not reset/delete/rebase it as a shortcut.
- [ ] Validate against an isolated Supabase Preview environment with synthetic data and distinct JWTs.
- [ ] Perform a read-only Production preflight and explicit user approval before any Production migration.
- [ ] Prepare rollback and data-restoration plan.

## Release decision

**NO-GO for multi-user CRM contact exposure** while broad authenticated SELECT policies remain live or until equivalent effective controls are proven. Keep Production unchanged. The safest next implementation step is to complete the direction-grant schema/consumer and legacy ownership inventory, then draft a feature-only migration and multi-user RLS tests. The initial `workspace_accounts` / `workspace_contacts` examples in this document are superseded by the direction-first architecture correction above.
