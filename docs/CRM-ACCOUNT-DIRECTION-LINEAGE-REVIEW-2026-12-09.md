# CRM account-to-direction lineage review — 2026-12-09

## Scope and safety
Read-only inspection of Production CRM schema metadata, foreign-key definitions, and aggregate relationship cardinality. No account/contact field values, names, notes, email addresses, or phone numbers were read. No Production resources or data were changed.

Repository review is against PR #21 head `f3ffc7e179562265a39a9511ab12e5d027ee461f`.

## Confirmed Production structure
- `accounts` has no `workspace_id` or `direction_id`.
- `contacts` has `account_id`, but no `workspace_id` or `direction_id`.
- `contacts.account_id` references `accounts.id`.
- Direction-bearing operational tables reference accounts and/or contacts while carrying their own `direction_id`:
  - `activities`: account, contact, opportunity, direction.
  - `leads`: account, contact, direction.
  - `opportunities`: account, contact, direction.
  - `touchpoints`: account, contact, direction.
  - `delivery_projects`: account, opportunity, direction.
- These are operational references, not a direct, authoritative account ownership mapping. In particular, the FK definitions do not enforce that an attached account/contact is assigned exclusively to the row's direction.

## Aggregate observation (not an ownership proof)
A read-only aggregate over the current three Production accounts found:
- 3 accounts with one distinct direction represented among linked rows in the inspected operational tables.
- 0 accounts with multiple represented directions.
- 0 accounts with no represented direction in that limited set of relationships.
- All 3 contacts have a matching account parent.

This is a small current-data snapshot. It does not prove the model is single-direction, does not establish historical ownership, and must not be used to assign direction IDs during migration. Future accounts may be shared across directions, and the present FKs do not prevent cross-direction associations.

## Application-layer findings
- The current React account summary query selects only non-note fields and filters by `workspace_id`; the contacts query similarly filters by `workspace_id` and limits fields to name/email/phone/job title/account ID.
- Those workspace predicates depend on the tenant-ready schema contract; Production currently lacks these columns, and the feature remains gated. Do not enable tenant flags against Production.
- General account/contact note fields remain excluded from current UI projections and input types, but this is not a database authorization boundary.

## Decision
**NO-GO for deriving account or contact note authorization from the current operational links alone.** The existing schema offers directional context but no canonical account-to-direction ownership relation or enforced consistency rule.

## Required next design decision
Choose and document one of these models before writing private-note DDL:
1. Workspace-shared account/contact notes, with a workspace-level PII capability; or
2. Direction-scoped notes, with an explicit trusted multi-direction access model and rules for shared accounts/contacts.

Do not add `crm_account_directions` or `crm_contact_directions` as an assumed fix. Any such relation requires an explicit architecture decision, source-of-truth definition, data reconciliation plan, and database-enforced consistency tests.

## Next safe work
- Inventory SQL, views, RPCs, Edge Functions, exports, reports, and app consumers of legacy `accounts.notes` and `contacts.notes`; current GitHub code-search responses were incomplete and are not an exhaustive inventory.
- Review account/contact role capabilities and classify whether notes are workspace-level shared CRM data or direction-restricted operational data.
- Only then prepare isolated PostgreSQL contracts for valid workspace + direction combinations, denied workspace-only/direction-only access, shared-parent cases, cross-direction links, and cross-tenant references.
- Keep Production unchanged; no migrations, backfills, legacy-field clearing, Auth/RLS changes, or deployment without explicit approval.
