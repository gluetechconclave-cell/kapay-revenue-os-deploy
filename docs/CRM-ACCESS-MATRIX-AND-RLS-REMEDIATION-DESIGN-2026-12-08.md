# CRM access matrix and remediation design — 2026-12-08

## Status and safety boundary

**Design artifact only. Not an approved Production change.** This document translates the live read-only audit into a reviewable access contract. It does not modify schema, policies, data, Auth, secrets, Cloudflare configuration or deployments.

Target model: hybrid CRM with a reusable company directory and restricted personal/contact data. The application must fail closed until the association model is explicit and multi-user tests pass.

### Architecture correction — workspace tenant boundary + direction module boundary

**Correction to the previous draft:** the direction-only association proposal below is superseded by the existing workspace-first application and SQL review artifacts (`docs/sql/WORKSPACE-IDENTITY-CORE-DRAFT.sql`, `CRM-TENANT-ADDITIVE-DRAFT.sql`, `CRM-TENANT-RLS-DRAFT.sql`, and the tenant integration contracts). Those artifacts are still review drafts, not live schema.

The scopes are complementary, not duplicate role systems:

- **Workspace membership** is the customer/tenant data boundary. Each CRM account/contact and its dependent business records belongs to one workspace. A workspace member may access only that workspace's rows, subject to role-based read/write rules.
- **Direction membership** is the existing internal/module authorization boundary. Keep `private.direction_memberships`, `private.user_roles`, `private.has_direction_access(direction_id)`, `private.can_edit_direction(direction_id)`, and `private.is_admin()` as an additional gate on direction-scoped operational records during transition.
- **Workspace direction access** (`workspace_direction_access`) controls which product modules are enabled in a workspace. It does not replace direction authorization and does not itself grant access to CRM PII.
- Personal finance, tax, payment instruments and payout preferences remain user-owned and are not shared merely because users share a workspace.

Therefore do **not** add `crm_account_directions` / `crm_contact_directions` as a parallel ownership layer for the current workspace-owned CRM model. Do not apply any of the workspace drafts until the failed Supabase branch is diagnosed and isolated validation passes.

The live `accounts` and `contacts` tables still lack `workspace_id`; current broad authenticated SELECT policies remain a critical blocker. React workspace-aware hooks and flags do not provide security until database RLS and constraints are present and validated.

## Verified live schema facts

Read-only inspection of the existing Supabase Production project found:

- `public.accounts`: `id`, `name`, `website`, `industry`, `company_size`, `country`, `city`, `notes`, `status`, `created_by`, timestamps.
- `public.contacts`: `id`, `account_id`, `full_name`, `email`, `phone`, `job_title`, `notes`, `created_by`, timestamps.
- Neither table currently has a `workspace_id` or `direction_id` column.
- The live SELECT policies `accounts_read_authenticated` and `contacts_read_authenticated` use only `auth.uid() IS NOT NULL`.
- Consequently, `accounts.notes` is also exposed to every authenticated user, not just company metadata; contacts expose name, email, phone, title and notes.
- The production policy metadata audit is not equivalent to exercising real JWTs from multiple users.

## Proposed access matrix

| Data class | No active workspace membership | Active workspace member | Analyst / finance viewer | Owner/admin/manager/operator | Cross-workspace user |
|---|---|---|---|---|---|
| Company directory fields | Deny | Read within active workspace | Read | Read/write within role contract | Deny |
| Account notes/status | Deny | Restricted relation; only explicitly authorized roles | Deny by default | Read/write for owner/admin/manager/operator with audit | Deny |
| Contact name/email/phone/title/notes | Deny | Read within active workspace only if the workspace PII policy explicitly permits it | Default deny or field-minimized access until explicitly approved | Read/write within role contract; access audited | Deny |
| CRM account/contact creation | Deny | Deny by default | Deny | Create only in an authorized workspace; server/database verifies actor | Deny |
| Workspace reassignment / ownership transfer | Deny | Deny | Deny | Separate privileged, audited workflow | Deny |
| Direction-scoped sales/operations rows | Deny | Workspace gate plus existing direction gate | Read only where both gates permit | Write only where both workspace and direction gates permit | Deny |
| Personal finance/tax/payment details | Deny | Own records only | Own records only | Own records only unless separately approved | Deny |

### Account notes classification and storage boundary

**Decision for the security design:** treat `accounts.notes` as restricted free-text business data, not as ordinary company-directory metadata. Free text can contain personal data, negotiation details, credentials accidentally pasted by users, or other confidential material; therefore analysts and finance_viewers receive no direct access by default. Workspace membership alone is not sufficient.

A PostgreSQL row policy cannot hide one column from a user who can SELECT the row. A column-level REVOKE is also not a reliable fix while a broader table-level SELECT grant remains effective. The preferred additive migration design is therefore:

1. Create a separate `public.account_private_notes` relation keyed one-to-one by `account_id`, carrying the same `workspace_id`, note text and audit timestamps.
2. Backfill note values in an isolated migration and verify row counts, workspace matches and checksums before clearing the original `accounts.notes` values. Keep the original column only as an empty compatibility field during the transition; it must not retain the source text.
3. Apply RLS to the new relation with a dedicated helper that derives the caller from `auth.uid()` and allows only active workspace roles `owner`, `admin`, `manager`, and `operator`. Analysts and finance_viewers are denied even if they can read ordinary account directory fields.
4. Require workspace equality between the note row and parent account using a composite foreign key or equivalent database trigger. Never trust a client-supplied workspace ID.
5. Add negative contracts for analyst, finance_viewer, suspended member, cross-workspace member, and unauthenticated access; test INSERT/UPDATE/DELETE as well as SELECT. Also assert that direct reads from `accounts` no longer return the original note content.
6. Only after the isolated migration and all contracts pass, decide whether to drop the now-empty legacy `accounts.notes` column in a later cleanup migration.

This is a proposed security default, not a claim that Production has been changed. The live `accounts.notes` values remain exposed under the currently observed broad authenticated SELECT policy until an approved and validated database remediation is deployed. Keep all account-note features disabled for untrusted workspace roles in the application during the interim; client-side hiding is not a security boundary.

### Important distinction

Workspace is the tenant boundary; direction is a module-level authorization boundary. An account/contact is not assigned to a direction in the current schema, so it must not be assigned a guessed direction based on a lead, task, touchpoint or foreign-key reference. Direction-scoped operational records retain their direction predicates and gain an additional workspace gate. Contact PII policy must be decided explicitly by workspace role/data class; a generic workspace SELECT policy should not be assumed to be sufficient protection for all PII.

### Additional read-only integrity checks

- Current Production snapshot: 3 account rows and 3 contact rows; all 6 rows have non-NULL `created_by` values. This is only a current snapshot, not a guarantee for historical imports or future writes.
- The only direct CRM foreign key found is `contacts.account_id → accounts.id`. It links a contact to a company but does not establish workspace or direction authorization.

## Data-model boundary and rollout sequence

The live database has no workspace registry or membership model, while the React feature branch and the repository's review drafts already implement a workspace-first target. The correct path is additive and staged:

1. Create the workspace identity foundation only in an isolated database; preserve the existing profile trigger and legacy direction roles.
2. Add workspace ownership to CRM parent rows and then dependent sales/operations rows. Keep columns nullable only during controlled backfill; they are not a security boundary until all in-scope rows are mapped, constraints validated, and RLS enabled.
3. Use composite same-workspace foreign keys for account/contact/opportunity/project edges. Do not infer workspace from `direction_id`.
4. Preserve the existing direction RLS as an additional gate on direction-scoped operational tables. Workspace and direction policies must intersect, never accidentally OR-broaden access.
5. Treat `touchpoints` specially: derive workspace from validated account/contact parents, reject missing or mixed-workspace parents, and never trust browser-supplied `workspace_id`.
6. Treat `offers` as direction-owned or workspace-owned only after explicit ownership semantics are proven. A plain `delivery_projects.offer_id → offers.id` FK is not sufficient to prove same direction/workspace.
7. Keep legacy affiliate catalogue rows restricted; do not expose or copy them to new workspaces without provenance/licensing review.
8. Keep personal finance/tax/payout details user-scoped.

The workspace SQL files remain review drafts outside `supabase/migrations/`; no live Production workspace tables exist. The existing `demo_workspaces` snapshot assignment is a separate demo-seeding mechanism and must not be mistaken for the customer workspace registry.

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
