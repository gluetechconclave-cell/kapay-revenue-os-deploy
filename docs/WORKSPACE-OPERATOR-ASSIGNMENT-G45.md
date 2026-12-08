# G45 — operator assigned-only CRM and sales RLS contract

**Status:** disposable PostgreSQL contract only. Not a migration and not installed in Supabase.

## Authorization model

- Owner/admin/manager can read and update operational records in their workspace; manager can assign records to active workspace members.
- Analyst can read workspace operational rows but cannot write.
- Operator can read/update only CRM and sales rows assigned to their authenticated user ID.
- Operator inserts must assign the new row to the authenticated user; operators cannot create or reassign another user's work.
- Finance viewer cannot access operational detail through this contract.
- Composite `(workspace_id, assigned_to)` FK ensures an assignee is a member of the same workspace.
- Workspace identity is immutable. No DELETE grant/policy is provided.

## Contract coverage

- Two operators see only their own assigned CRM/sales rows.
- Each operator can update their own row but cannot update another operator's row.
- Operator cannot transfer an assigned row to another user or insert a row for another user.
- Manager can see all workspace rows and assign to another workspace member.
- Composite FK rejects an assignee who belongs only to another workspace.
- Analyst is read-only; finance viewer sees no operational rows.
- RLS + FORCE RLS are enabled; private membership data is not directly readable.

## Limits

- The fixture tests a generic CRM/sales record table, not every production table's final policy.
- Operator assignment semantics must be applied consistently to each actual CRM/sales table and tested in hosted Supabase-compatible staging.
- This is not a migration. No live database, Production data, financial records, secrets, deployment or paid service changed.
