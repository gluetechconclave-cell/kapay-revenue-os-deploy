# G47 — CRM and sales ownership mapping

**Status:** disposable PostgreSQL contract only. This is a schema/authorization mapping proposal, not a migration.

## Existing column semantics

- `accounts.created_by` and `contacts.created_by` are creator provenance. They are not assignment fields and do not grant operator write access.
- `leads.owner_id` and `opportunities.owner_id` are the candidate assignment fields for assigned-only operator writes. Existing values are not backfilled or trusted as assignment until a separately reviewed migration proves their provenance.
- The active workspace is a client query scope only. RLS derives the user's role from authenticated identity and server-owned membership rows.

## Proposed authorization

1. Owner/admin/manager can create/update workspace CRM and sales records.
2. Operator retains workspace-wide read access for CRM/sales, consistent with `crm.read` and `sales.read` in G14, but can insert only self-owned leads/opportunities and update only rows whose old and new `owner_id` equal `auth.uid()`.
3. Operator cannot create/update accounts or contacts; no verified assignment column exists there.
4. Analyst can read but not write CRM/sales rows. finance_viewer cannot read operational CRM/sales rows.
5. Manager can reassign leads/opportunities to another active member of the same workspace.
6. Composite `(workspace_id, owner_id)` FKs reject cross-workspace owners. A trigger additionally rejects assignment to an existing suspended membership; FK alone cannot enforce membership status.
7. A BEFORE INSERT trigger derives accounts/contacts `created_by` from `auth.uid()`, overriding caller-supplied provenance. Creator and workspace identity remain immutable after insertion.
8. INSERT and UPDATE policies are separate; there is no DELETE policy or DELETE grant.

## Test coverage

`tests/crm-sales-owner-mapping-g47-contract.sql` verifies:
- accounts/contacts creator provenance is server-derived on INSERT and immutable on UPDATE;
- operators read workspace CRM/sales rows but cannot write accounts/contacts;
- operators can insert self-owned and update self-owned leads/opportunities, but cannot create for another owner, edit another owner’s row or reassign;
- a suspended membership cannot receive a new lead assignment;
- manager can reassign to an active same-workspace member but not a cross-workspace member;
- analyst read-only and finance_viewer operational denial;
- workspace identity immutability, RLS + FORCE RLS and private membership-table isolation.

## Release limits

- This is a disposable PostgreSQL contract, not a Supabase migration.
- It does not prove the hosted live RLS policy set or actual Auth/PostgREST behavior.
- No backfill or assignment inference from existing `created_by`/`owner_id` values is authorized by this document.
- The live CRM tables still require explicit tenant ownership columns, composite foreign keys and final per-table RLS policies in staging before `VITE_ENABLE_TENANT_DATA` or operator assignment UI is enabled.
