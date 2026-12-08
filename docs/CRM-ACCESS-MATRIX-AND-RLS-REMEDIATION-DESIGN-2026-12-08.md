# CRM access matrix and remediation design — 2026-12-08

## Status and safety boundary

**Design artifact only. Not an approved Production change.** This document translates the live read-only audit into a reviewable access contract. It does not modify schema, policies, data, Auth, secrets, Cloudflare configuration or deployments.

Target model: hybrid CRM with a reusable company directory and restricted personal/contact data. The application must fail closed until the association model is explicit and multi-user tests pass.

## Verified live schema facts

Read-only inspection of the existing Supabase Production project found:

- `public.accounts`: `id`, `name`, `website`, `industry`, `company_size`, `country`, `city`, `notes`, `status`, `created_by`, timestamps.
- `public.contacts`: `id`, `account_id`, `full_name`, `email`, `phone`, `job_title`, `notes`, `created_by`, timestamps.
- Neither table currently has a `workspace_id` or `direction_id` column.
- The live SELECT policies `accounts_read_authenticated` and `contacts_read_authenticated` use only `auth.uid() IS NOT NULL`.
- Consequently, `accounts.notes` is also exposed to every authenticated user, not just company metadata; contacts expose name, email, phone, title and notes.
- The production policy metadata audit is not equivalent to exercising real JWTs from multiple users.

## Proposed access matrix

| Data class | Authenticated workspace member | Assigned direction member | Record creator / owner | Workspace admin | Cross-workspace user |
|---|---|---|---|---|---|
| Company directory: name, website, industry, size, country, city | Read within explicitly shared directory scope | Read within explicitly shared directory scope | Read | Read | Deny by default |
| Account notes and internal status | Deny unless assigned/authorized | Read; edit only with direction write permission | Read/edit subject to membership | Read/edit | Deny |
| Contact name, email, phone, job title | Deny unless assigned/authorized | Read; edit only with direction write permission | Read/edit subject to membership | Read/edit | Deny |
| Contact notes | Deny unless assigned/authorized | Read; edit only with direction write permission | Read/edit subject to membership | Read/edit | Deny |
| Account/contact creation | Only through an authorized workspace/direction context | Create in assigned direction | N/A | Create in managed workspace | Deny |
| Ownership or direction reassignment | Deny | Deny | Deny | Explicit privileged workflow only, audited | Deny |

### Important distinction

A company directory may be shared **inside one workspace** if the business owner chooses that behavior. It must not become globally visible across unrelated workspaces. Account notes, contact records and contact PII are not part of the generally shared directory.

### Additional read-only integrity checks

- Current Production snapshot: 3 account rows and 3 contact rows; all 6 rows have non-NULL `created_by` values. This is only a current snapshot, not a guarantee for historical imports or future writes.
- The only direct CRM foreign key found is `contacts.account_id → accounts.id`. It links a contact to a company but does not establish workspace or direction authorization.

## Data-model gap that must be resolved before policy implementation

The current `accounts` and `contacts` tables have no workspace/direction ownership key. A policy cannot reliably enforce creator/owner/admin/assigned-direction access from the present columns alone.

Recommended normalized model (names are proposals, not existing live objects):

1. Keep `accounts` as the company identity/directory entity, but move workspace-specific internal notes/status into a workspace-account association such as `workspace_accounts(workspace_id, account_id, direction_id, created_by, owner_id, notes, status)`.
2. Associate contacts with an explicit workspace/direction ownership record, either by adding an audited workspace association table or by introducing a normalized `workspace_contacts` relation. Do not rely on `contacts.account_id` alone to establish authorization.
3. Preserve creator/owner provenance. Current Production rows have populated `created_by`, but imported and future records must still be validated; do not infer ownership from current direction or from the first user who opens a record.
4. If a contact is intentionally shared across several directions, model those grants explicitly. Avoid a single broad authenticated read policy.
5. Make account/contact membership associations the source of truth for RLS, not client-supplied workspace or direction identifiers.

Before choosing between a join table and direct ownership columns, inspect all existing foreign keys, consumers, migrations and historical rows. The migration must preserve current IDs and references and must not silently grant ownership.

## RLS contract to implement in a feature migration only

- Remove broad `auth.uid() IS NOT NULL` SELECT policies from the eventual release migration.
- Use a stable SECURITY DEFINER helper only where necessary to avoid recursive policy evaluation; pin `search_path`, fully qualify objects, revoke public/anon execution and grant execute narrowly.
- Read access requires active workspace membership plus an explicit directory share or assigned direction membership.
- Write access additionally requires the direction/workspace write permission.
- Admin access is scoped to the workspace, never global.
- INSERT must validate that the actor is a member of the target workspace/direction and that creator/owner fields are server-derived or match `auth.uid()`.
- UPDATE must prevent ordinary users from changing workspace, direction, creator, owner or authorization fields. Ownership transfer must be a separately audited admin operation.
- DELETE should be denied by default for CRM records; use soft archive where product behavior requires it.
- Apply equivalent policies to association tables and any views/RPCs exposing CRM rows. Revoke unnecessary anon grants.

## Required automated tests

Use disposable PostgreSQL CI first, then a disposable Supabase Preview branch after its migration failure is diagnosed. Tests must run as distinct authenticated identities, not as postgres/service role.

1. User A in workspace W1 sees only explicitly shared account directory fields in W1.
2. User A cannot read account notes or contact PII without an explicit direction grant.
3. User B assigned to direction D1 can read and update D1 records but cannot read D2-only contacts.
4. Creator/owner retains access only while still an authorized workspace member, unless an explicit transfer policy says otherwise.
5. Workspace admin can administer records in W1 but cannot read W2.
6. A user from W2 cannot read, update, delete, or infer W1 records by guessed UUID.
7. Client-supplied workspace/direction IDs cannot forge ownership on INSERT.
8. UPDATE cannot reassign creator/owner/workspace/direction or broaden sharing.
9. NULL legacy creator/owner values fail closed until explicitly mapped.
10. Account notes, contact notes, email and phone are tested as protected fields, not just row visibility.
11. Views, RPCs, exports and search endpoints enforce the same visibility contract.
12. Query cancellation, pagination and cache invalidation do not leak rows after workspace switching.

## Migration and rollout gates

- [ ] Inspect existing CRM foreign keys, all consumers and all migrations on the current feature stack.
- [ ] Inventory legacy accounts/contacts, NULL creators, duplicate associations and ambiguous ownership.
- [ ] Confirm whether company directory sharing is workspace-wide or direction-scoped.
- [ ] Approve the association schema and legacy mapping rules.
- [ ] Implement feature-only migration and RLS policies; do not apply to Production.
- [ ] Pass disposable PostgreSQL tests under multiple authenticated identities.
- [ ] Diagnose the existing Supabase development branch `MIGRATIONS_FAILED`; do not reset/delete/rebase it as a shortcut.
- [ ] Validate against an isolated Supabase Preview environment with synthetic data and distinct JWTs.
- [ ] Perform a read-only Production preflight and explicit user approval before any Production migration.
- [ ] Prepare rollback and data-restoration plan.

## Release decision

**NO-GO for multi-user CRM contact exposure** while broad authenticated SELECT policies remain live or until equivalent effective controls are proven. Keep Production unchanged. The safest next implementation step is schema/consumer inventory and an explicit legacy ownership mapping plan, followed by feature-branch migration and multi-user RLS tests.
