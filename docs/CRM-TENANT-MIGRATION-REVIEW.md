# CRM tenant migration — additive draft review

**Status:** SQL review draft only; intentionally outside `supabase/migrations/`.  
**Live database:** read-only inspected; no DDL, DML, backfill, RLS policy or flag change was executed.

## Included tables

`accounts`, `contacts`, `leads`, `opportunities`, `tasks`, `activities`, `delivery_projects`.

The draft adds nullable `workspace_id`, a workspace FK, and composite same-workspace FKs for confirmed CRM edges. Existing single-column FKs remain in place during transition. Composite FKs are declared `NOT VALID`: PostgreSQL checks new writes only when the referencing key is fully non-NULL. Because `workspace_id` remains nullable during transition, a row with NULL `workspace_id` can bypass a composite FK under the default `MATCH SIMPLE` behavior. Therefore these constraints are not tenant isolation by themselves. Before any tenant data is exposed, every in-scope row must receive an approved workspace, the columns must be made `NOT NULL`, the constraints must be validated, and RLS must independently enforce membership. Validation is a later gated step.

## Confirmed relationship graph

- contacts → accounts
- leads → accounts, contacts
- opportunities → accounts, contacts
- tasks → accounts, opportunities
- activities → accounts, contacts, opportunities
- delivery_projects → accounts, opportunities

The live schema also has `delivery_projects.offer_id → offers.id`. The `offers` table is not included in this migration cut, so that edge remains a release blocker: it must be brought into the ownership contract before the full delivery-project module can be enabled.

## Why workspace_id stays nullable

The preflight showed that core rows have owner/creator evidence, but that does not authorize guessing the legacy Auth user → workspace mapping. Existing rows must remain untouched until a reviewed mapping is approved. This draft does not run a backfill.

## Required execution gates

1. Apply identity-core draft to a disposable Supabase-compatible database.
2. Apply this additive schema draft there.
3. Insert synthetic workspaces and exercise all same-workspace and cross-workspace relationships.
4. Prepare a reviewed Auth user → workspace mapping from authoritative ownership evidence.
5. Backfill only explicitly mapped rows; leave ambiguous/orphan rows NULL and quarantine them.
6. Run orphan, parent-child mismatch, FK validation and RLS negative tests.
7. Include `offers` and `touchpoints` before enabling delivery-project/timeline flows.
8. Enable `NOT NULL` only after unmapped-row count is zero and all constraints validate.
9. Keep application feature flags disabled until every repository, export, analytics path and background job is tenant-scoped.

## Rollback

Because this is additive and nullable, the rehearsal rollback is to discard the isolated database. A production rollback plan must preserve newly created tenant records and must not drop workspace columns blindly after live writes begin. No production rollback is authorized or performed.
