# Tenant migration contract — same-workspace relational integrity

**Status:** isolated contract only; not a production migration.  
**Test:** `tests/tenant-workspace-composite-fk-contract.sql`  
**Scope:** CRM relationship pattern; the production table/column definitions must be re-verified before adaptation.

## Design

A tenant-owned parent row exposes a unique key on `(workspace_id,id)`. Every child edge to that parent references both columns:

```sql
unique (workspace_id, id),
foreign key (workspace_id, parent_id)
  references public.parent_table(workspace_id, id)
```

This prevents a child row in workspace A from referencing a parent row in workspace B, even when the globally unique parent UUID is known.

The isolated contract covers:
- contacts → accounts;
- opportunities → accounts and contacts;
- tasks → opportunities;
- optional parent references remaining NULL;
- rejection of cross-workspace references at the database constraint boundary.

## Migration sequence

1. Add nullable `workspace_id` to the core tables in an isolated database.
2. Add unique `(workspace_id,id)` constraints after checking duplicate pairs.
3. Backfill only rows with an explicit approved legacy owner → workspace mapping.
4. Add composite foreign keys as `NOT VALID` where supported; validate after orphan/mismatch queries.
5. Keep old single-column foreign keys until composite constraints validate and application queries are updated.
6. Switch writes to provide workspace_id and enforce same-workspace relationships.
7. Enable workspace RLS with both `USING` and `WITH CHECK`; verify negative cross-workspace reads and writes.
8. Enforce `NOT NULL` only for tables where every valid row is guaranteed to have a workspace.
9. Only then consider removing superseded constraints or enabling production feature flags.

## Important boundaries

- This contract does not authorize a production backfill.
- A globally unique UUID is not a tenant authorization mechanism.
- `created_by`, `owner_id` and `assigned_to` remain Auth identities. Their active-workspace membership must be checked separately; do not add a foreign key to an active-only filtered membership view.
- Shared `directions` are not tenant-owned parents. Preserve ordinary direction references and use the separate workspace-direction access relation.
- Affiliate catalogue rows with NULL owner evidence remain unmapped until an explicit ownership decision is recorded.
- Personal finance tables remain user-scoped and are not included in this CRM composite-FK cutover.
- Touchpoints remain blocked until its nullable account/contact references are checked for orphan, dual-parent and cross-workspace cases.

## Acceptance criteria

- Same-workspace parent/child references succeed.
- Cross-workspace parent/child references fail at the database constraint.
- Optional NULL references remain valid where the existing schema permits them.
- Existing data is not silently reassigned.
- All production migrations are first rehearsed against an isolated schema snapshot and reviewed before application.
