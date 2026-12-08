# G47 — mapping assignment policy to the existing CRM/sales columns

**Status:** schema/code evidence review plus disposable PostgreSQL contract. Not a migration. No hosted Supabase DDL or data writes.

## Verified from the current generated Supabase types and React hooks

| Relation | Existing identity column | What it means in current app | Operator edit policy |
|---|---|---|---|
| `accounts` | `created_by` (nullable) | Creator provenance; insert hook writes authenticated user ID | Read-only for operator until a separate assignment field/policy is designed |
| `contacts` | `created_by` (nullable) | Creator provenance; insert hook writes authenticated user ID | Read-only for operator until a separate assignment field/policy is designed |
| `leads` | `owner_id` (nullable) | Business record owner; insert hook defaults to authenticated user ID | Assigned-only edit may be enabled behind `operatorAssignmentReady` |
| `opportunities` | `owner_id` (nullable) | Business record owner; insert hook defaults to authenticated user ID | Assigned-only edit may be enabled behind `operatorAssignmentReady` |

The current generated types do not contain a separate `assigned_to` column on these four relations. The generic G45 `assigned_to` contract therefore cannot be copied verbatim into a live migration.

## Security decisions

1. Never equate `created_by` with current assignment. A creator may leave a workspace or transfer a record; creator provenance must remain immutable and does not confer ongoing write authority.
2. For accounts and contacts, operator writes stay disabled until the product explicitly chooses an assignment model and the schema/RLS support it.
3. For leads and opportunities, `owner_id` is the candidate assignment field. Its write authority must be checked against the active membership in the same workspace, not against caller-supplied role/workspace claims.
4. Operator INSERT requires `owner_id = auth.uid()`. Operator UPDATE requires the old and new `owner_id` to remain `auth.uid()`; reassignment is reserved for owner/admin/manager.
5. Composite `(workspace_id, owner_id)` foreign keys must reference active workspace memberships, preventing assignment to a user who belongs only to another workspace.
6. Workspace identity is immutable. Analysts can read but not write; finance_viewer cannot read operational CRM/sales rows.
7. The UI flag `VITE_ENABLE_OPERATOR_ASSIGNMENT_UI` remains off until hosted staging confirms the exact live policies and two-user behavior.

## Test coverage

`tests/crm-sales-owner-mapping-g47-contract.sql` models the existing column semantics:
- accounts/contacts: creator provenance is not an assignment capability;
- leads/opportunities: owner_id drives assigned-only operator writes;
- two operators, one manager, analyst, finance_viewer and a second workspace;
- no operator reassignment or cross-workspace owner reference;
- manager can reassign to a member of the same workspace;
- workspace_id and created_by are immutable;
- RLS + FORCE RLS and private membership table isolation.

## Release limits

- This is a disposable PostgreSQL contract, not a Supabase migration.
- It does not prove the hosted live RLS policy set or actual Auth/PostgREST behavior.
- No backfill or assignment inference from existing created_by/owner_id values is authorized by this document.
- The live CRM tables still require explicit tenant ownership columns, composite foreign keys and final per-table RLS policies in staging before `VITE_ENABLE_TENANT_DATA` or operator assignment UI is enabled.
