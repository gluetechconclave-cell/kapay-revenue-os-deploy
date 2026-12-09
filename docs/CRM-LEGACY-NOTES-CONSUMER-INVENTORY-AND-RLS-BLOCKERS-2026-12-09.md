# CRM legacy notes consumer inventory and tenant RLS draft blockers — 2026-12-09

## Scope and method
Review against PR #21 head `a4d1ad7e9a2637021582eb5e4589c340f7c7332a`.
Inspected the CRM tenant/notes SQL drafts, account-private-notes contract, CRM tenant relational and integration contracts, account/contact React hooks and panels/tests, relevant lead/opportunity/delivery hooks, generated Supabase types, and the affiliate postback Edge Function. GitHub's code-search endpoint did not provide a complete repository-wide result; this document distinguishes confirmed references from uncompleted inventory.

No Production row values, notes, PII, secrets, or payloads were read. No Production changes.

## Confirmed account/contact note containment
- `react-app/src/features/accounts/useAccounts.ts` selects an explicit account summary projection without `notes`; `AccountInput` excludes `notes`.
- `react-app/src/features/contacts/useContacts.ts` selects an explicit contact summary projection without `notes`; `ContactInput` excludes `notes`.
- Account/contact panels no longer expose a notes editor. Their test fixtures still include synthetic legacy `notes` properties, while regression assertions check that note text is not rendered.
- Generated `database.types.ts` still contains legacy `notes` columns in table row/insert/update types. Generated types are not themselves a query, but they leave a typed route for other consumers unless feature input types/projections keep excluding it.
- No dedicated `contact_private_notes` relation or corresponding SQL/contract exists in the reviewed tree.

## Other note-bearing CRM features (not the account/contact notes under review)
- `react-app/src/features/leads/useLeads.ts` includes `leads.notes` in its summary query and input type.
- `react-app/src/features/opportunities/useOpportunities.ts` includes `opportunities.notes` in its summary query; its input type is separately defined.
- `react-app/src/features/delivery-projects/useDeliveryProjects.ts` includes `delivery_projects.notes` in its summary and input types.
- `supabase/functions/affiliate-postback/index.ts` accepts a bounded `notes` query parameter and writes it to `affiliate_conversions.notes`; it also writes a fixed system note to `affiliate_commissions.notes`.
These are separate business-object fields, not evidence that account/contact notes are still consumed. They need their own classification and access review; do not remove them as part of this account/contact containment.

## Critical draft inconsistency: Direction ownership columns
The current `docs/sql/CRM-TENANT-ADDITIVE-DRAFT.sql` adds `workspace_id` to accounts and contacts, but does not add `direction_id` to either table.
However, `docs/sql/CRM-TENANT-RLS-DRAFT.sql` creates restrictive policies for accounts and contacts that call:
- `private.has_direction_access(direction_id)`
- `private.can_edit_direction(direction_id)`

The existing `tests/crm-tenant-migration-integration-contract.sql` creates a synthetic legacy schema where accounts and contacts already have `direction_id NOT NULL`. It therefore does not reproduce the current Production schema plus the additive draft. This test can pass while the actual draft sequence fails at policy creation or is semantically inconsistent with the intended multi-direction/shared-account model.

**NO-GO:** Do not apply `CRM-TENANT-RLS-DRAFT.sql` as written. The current test does not validate its applicability to the actual Production baseline. This is a schema-contract defect, not merely a missing test case.

## Authorization classification recommendation (design proposal, not deployed)
1. Treat account notes as Workspace-shared CRM content only if the business owner explicitly accepts that every role granted account-level private-note capability may see the same note regardless of Direction. Keep a dedicated relation and separate capability from broad account-directory access.
2. Treat contact notes as more sensitive person-related data. Do not infer their authorization from account visibility alone. Define a dedicated contact-private-notes relation and an explicit role/PII capability, with workspace membership and any required direction access intersecting where the contact is genuinely direction-scoped.
3. Before any Direction predicate is added to account/contact rows or notes, define trusted shared-account/shared-contact semantics. The current operational links are not an authoritative ownership relation and do not enforce same-direction parent edges.
4. Keep lead/opportunity/delivery-project notes as distinct fields pending their own role/PII review.

## Remaining inventory limits
This is a targeted source inventory, not yet an exhaustive scan of all 143 relevant source/document/test files. Remaining work: scan all app modules, SQL migrations/views/RPCs, edge functions, exports/report paths and generated type references for legacy account/contact notes; then classify each use as read/write, privileged backend, or test-only. Do not claim absence of other consumers until that scan completes.

## Required next actions
- Correct the RLS draft and integration fixture to match the real schema: accounts/contacts have workspace ownership in the tenant model, while Direction association must be modelled explicitly and safely for shared records; do not add a single direction_id column by assumption.
- Add isolated contracts for workspace-shared account notes, contact PII/private notes, role capability matrix, cross-tenant denial, cross-direction/shared-parent cases, and forged client scope.
- Keep all SQL in docs draft area and tests in ephemeral PostgreSQL CI. No Production DDL, migration, backfill, note clearing, Auth/RLS change, or deployment without explicit approval.
