# G44 — shared-user multi-workspace RLS contract

**Status:** disposable PostgreSQL contract only. Not a migration and not installed in Supabase.

## Scenario

A synthetic identity is an owner in Workspace Alpha and an analyst in Workspace Beta. Other test identities belong to only one workspace. The active-workspace claim is client-controlled and is intentionally not used by the database authorization helper.

## Assertions

- RLS and FORCE RLS are enabled on a tenant-owned record table.
- A shared identity can read rows in both workspaces because it has independent active memberships in both; its role is evaluated separately in each workspace.
- An Alpha-only owner cannot read or insert into Beta by spoofing `request.jwt.claim.workspace_id`.
- The shared identity can update an Alpha row as owner but cannot update a Beta row as analyst.
- A row's `workspace_id` is immutable even when the same user is a member of both source and target workspaces.
- Finance-viewer membership does not grant operational write access.
- The private membership relation is not directly readable by authenticated users.

## Interpretation

The active workspace selector is a client-side query scope, not a security credential. RLS authorizes against `auth.uid()` plus server-owned membership rows. A user who legitimately belongs to multiple workspaces may access each one; the client selector merely controls which one the UI currently displays. Changing a client claim cannot create membership.

## Limits

- Synthetic Auth claims and disposable PostgreSQL do not prove hosted Supabase Auth/PostgREST behavior.
- This contract uses a narrow generic record table to test membership semantics; it does not replace the final composite-FK/RLS contracts for every business table.
- No hosted Supabase schema, Production data, financial record, secret, provider, deployment or paid resource was changed.
