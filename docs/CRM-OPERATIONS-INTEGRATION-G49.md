# G49 — CRM ↔ Operations integration readiness

**Status:** architecture and release-gate audit only. No live schema, application, data, or deployment changes.
**Branch:** `feature/tenant-data-mapping`
**Decision:** NO-GO for enabling tenant CRM/Operations data against the current hosted Supabase project.

## Scope

Reviewed the React data-access hooks for:
- CRM: accounts, contacts, leads, opportunities.
- Operations: tasks, activities, delivery projects.
- Workspace context, query scoping, cache invalidation, and the G48 live RLS audit.

## Application integration observed

| Resource | Cross-module relationships | Workspace-mode query behavior | Write behavior |
|---|---|---|---|
| Accounts | Parent of contacts; referenced by leads/opportunities/tasks/activities/projects | Adds `workspace_id`; workspace-aware query key | Create/update scoped by workspace |
| Contacts | Belongs to account; referenced by leads/opportunities/activities | Adds `workspace_id`; workspace-aware query key | Create/update scoped by workspace |
| Leads | Account/contact references | Direction + workspace predicates | Create/update scoped by workspace |
| Opportunities | Account/contact references; parent for tasks/activities/projects | Direction + workspace predicates | Create/update scoped by workspace |
| Tasks | Account/opportunity references; assignee field | Direction + workspace predicates | Create/update scoped by workspace |
| Activities | Account/contact/opportunity references | Direction + workspace predicates | Create/update scoped by workspace |
| Delivery projects | Account/opportunity references; owner field | Direction + workspace predicates | Create/update scoped by workspace |

The React hooks use the workspace ID as a client query scope and include it in workspace-mode writes. WorkspaceProvider fails closed when membership lookup fails or no active membership exists. The selected workspace remains a scope hint, not an authorization claim.

## Hosted database evidence (read-only)

The existing project `oliyosohbvroweyywzhf` is ACTIVE_HEALTHY on PostgreSQL 17.12, region `ap-southeast-1`.

A fresh read-only inspection confirms:
- `public.workspaces` and `public.workspace_memberships` are absent.
- The seven CRM/Operations tables do not have `workspace_id`.
- Accounts and contacts have nullable `created_by`.
- Leads and opportunities have `direction_id` and nullable `owner_id`.
- RLS is enabled but not forced on accounts, contacts, leads and opportunities; the G48 audit records the same state for tasks, activities and delivery_projects.
- Existing policies are direction-scoped for leads/opportunities and broad-authenticated or direction-edit based for accounts/contacts. No workspace membership predicate exists in these live policies.
- Security Advisor reports two private membership tables with RLS but no policies; authenticated/anon table grants were previously verified absent. Leaked Password Protection remains disabled and was not changed.

## Required relationship constraints before tenant activation

All relationships must be enforced by same-workspace composite foreign keys, not just React predicates:

1. contacts(workspace_id, account_id) → accounts(workspace_id, id)
2. leads(workspace_id, account_id/contact_id) → matching CRM parents
3. opportunities(workspace_id, account_id/contact_id) → matching CRM parents
4. tasks(workspace_id, account_id/opportunity_id) → matching CRM/sales parents
5. activities(workspace_id, account_id/contact_id/opportunity_id) → matching CRM/sales parents
6. delivery_projects(workspace_id, account_id/opportunity_id) → matching CRM/sales parents
7. Any direction-scoped relationship must preserve direction consistency where the domain requires it.

Nullable relationship fields must remain nullable only where the product contract permits an unlinked record. A valid workspace ID must be non-null before cutover. No ownership may be inferred from creator IDs, email addresses, current direction access, or single-user row counts.

## Release blockers

- No hosted workspace identity schema or membership relation.
- No workspace IDs on any of the seven business tables.
- Existing RLS policies are not tenant-aware; browser predicates cannot substitute for RLS.
- The G47 operator assignment model is not safe to apply to the hosted single-user/direction-scoped schema.
- The isolated PostgreSQL contracts do not prove hosted Supabase Auth, PostgREST, RLS, grants, or multi-user behavior.
- No approved disposable/staging Supabase target with the same migration baseline has been verified in this stage.

## Safe next actions

1. Keep `VITE_ENABLE_TENANT_DATA=false` and `VITE_ENABLE_OPERATOR_ASSIGNMENT_UI=false` for hosted Production.
2. Prepare a disposable/staging database with a known baseline; do not apply drafts to the existing Production project.
3. Apply the identity and additive CRM/Operations drafts only in that isolated target.
4. Run explicit ownership mapping preflight; all ambiguous legacy rows must be quarantined for owner review, never auto-assigned.
5. Apply composite FK and restrictive RLS drafts in the isolated target.
6. Verify two independent users across two workspaces for each relation edge, role, membership suspension, query-cache switching, and nested reads.
7. Run the React, PostgreSQL 17, and browser suites against the exact candidate commit.
8. Request separate approval before any Production migration, flag change, or publication.

## Change log

- Documentation-only G49 readiness record.
- No Supabase DDL/DML, Auth settings, secrets, provider operations, financial records, Cloudflare configuration, Production deployment, or paid resources were changed.
