# G48 — live CRM/sales RLS readiness audit

**Status:** read-only audit of the existing Supabase project. No schema or data changes.

## Verified project state

- Supabase project `oliyosohbvroweyywzhf` is `ACTIVE_HEALTHY`, PostgreSQL 17.12, region `ap-southeast-1`.
- `public.workspaces`, `public.workspace_memberships` and `public.workspace_direction_access` do not exist.
- Accounts, contacts, leads and opportunities have no `workspace_id` column.
- Accounts and contacts use nullable `created_by`; all 3 rows in each table currently have a creator.
- Leads and opportunities use nullable `owner_id`; all 3 rows in each table currently have an owner, but only one distinct owner value is present. This does not prove the semantics of owner_id as a multi-user assignment field.
- RLS is enabled on accounts, contacts, leads, opportunities, tasks, activities and delivery_projects, but FORCE RLS is off on all seven tables.
- Accounts/contacts SELECT policies allow any authenticated user to read rows. Their INSERT/UPDATE policies call `private.can_edit_any_direction()`, not a row-specific direction predicate.
- Leads/opportunities SELECT policies use `private.has_direction_access(direction_id)`; INSERT/UPDATE policies use `private.can_edit_direction(direction_id)`. These live policies do not yet constrain writes by `owner_id`.
- Private `direction_memberships` and `user_roles` have RLS enabled but no policies. A privilege check confirmed neither `anon` nor `authenticated` has table SELECT/INSERT/UPDATE/DELETE grants; the advisor warning is therefore not evidence of direct browser table access.
- Supabase Security Advisor also reports Leaked Password Protection disabled. This setting was not changed.

## Release decision

<badge color="danger">NO-GO for tenant rollout</badge>

The current Production schema is still direction-scoped, not workspace-scoped. The existing single-user dataset cannot establish safe multi-user assignment behavior. In particular:

1. Do not enable `VITE_ENABLE_TENANT_DATA` or `VITE_ENABLE_OPERATOR_ASSIGNMENT_UI`.
2. Do not apply the G47 owner_id assignment model to Production until a staging schema proves the intended owner semantics and multi-user RLS.
3. Resolve broad accounts/contacts read/write policies and add row-specific workspace/direction authorization before exposing tenant data.
4. Enable FORCE RLS and test owner/admin/manager/operator/analyst/finance_viewer using at least two independent authenticated users.
5. Keep personal financial profiles and payout instruments user-owned; do not migrate them into shared workspace scope.

## Reproducibility

`docs/sql/CRM-SALES-LIVE-RLS-PREFLIGHT-G48.sql` reproduces the metadata, RLS, policy, ownership-count and private-table privilege checks in one READ ONLY transaction followed by ROLLBACK.

The live audit was performed through the existing Supabase connector with `BEGIN TRANSACTION READ ONLY` and `ROLLBACK`. No SQL DDL/DML, migrations, branches, secrets or paid resources were used.
