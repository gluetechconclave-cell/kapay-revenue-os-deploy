# Offers and delivery-project tenant ownership audit — 2026-12-08

## Scope and safety

Read-only inspection of the existing Supabase Production schema for `offers`, `delivery_projects`, and `touchpoints`, plus review of the current workspace/CRM migration drafts.

No DDL, DML, RLS, Auth, Edge Function, secret, or Cloudflare configuration was changed. The findings are not authorization to run migrations.

## Verified live schema

### `public.offers`

Columns include:
- `id` (UUID primary key)
- `direction_id` (UUID, NOT NULL, FK to `directions.id`)
- `name`, `description`, `price`, `currency`, `billing_model`, `is_active`
- timestamps

No `workspace_id` column exists. Current read-only snapshot: 3 offers across 3 directions.

### `public.delivery_projects`

Columns include:
- `id`, `direction_id` (NOT NULL), `account_id` (NOT NULL)
- `opportunity_id` (nullable), `offer_id` (nullable)
- project name/status/dates/owner/notes and timestamps

The live FK `delivery_projects.offer_id → offers.id` is a single-column FK. It proves that an offer exists but does not prove that the offer belongs to the same direction or workspace as the delivery project. Current snapshot: 3 delivery projects across 3 directions.

### `public.touchpoints`

Columns include:
- `id`, `direction_id` (NOT NULL)
- nullable `account_id` and `contact_id`
- channel/source/campaign/external reference/occurred_at/created_at

No `workspace_id` or creator column exists. Current snapshot: 3 touchpoints across 3 directions.

## Implications for existing review drafts

The existing CRM additive draft covers seven tables, but deliberately excludes `offers` and `touchpoints`. A separate touchpoints draft adds `workspace_id` derived from account/contact parents and rejects mixed-workspace parents. This is a useful baseline, but it does not yet prove the full business relationship contract.

The delivery-project draft includes `workspace_id` and same-workspace links to accounts/opportunities, but its `offer_id` edge remains outside the tenant cut. The UI must not treat a valid single-column FK as proof of workspace/direction authorization.

## Recommended ownership contract for offers

Do not blindly add a single `workspace_id` to `offers`: offers are currently direction-owned, and one direction may be intentionally enabled in more than one workspace. A single owner column would force an unreviewed choice between exclusive ownership and cross-workspace sharing.

Preferred review design:
1. Keep `offers.direction_id` as the canonical direction owner.
2. Use the existing `workspace_direction_access(workspace_id, direction_id)` relation as the gate that a direction is enabled in a workspace.
3. Add a reviewed explicit association such as `workspace_offer_access(workspace_id, direction_id, offer_id)` only if product semantics require per-workspace offer visibility. Enforce its direction against both the workspace-direction grant and `offers(direction_id,id)`.
4. For `delivery_projects`, enforce that `(workspace_id,direction_id,offer_id)` resolves to an authorized offer association, not merely to an existing `offers.id`.
5. If offers are intentionally shared to every workspace with access to their direction, document that as the product rule and test it explicitly instead of introducing redundant association data.

## Touchpoints direction gate

The touchpoints draft derives workspace from account/contact parents. Since accounts and contacts do not have a direction column, the trigger cannot infer the direction from those parents. The draft now verifies that the derived workspace has an enabled `workspace_direction_access` row for the supplied `direction_id`, and rechecks it when parent IDs, workspace_id or direction_id change. The restrictive SELECT/write policies also intersect with that module grant and the existing direction-level policies. A focused disposable contract was added for forged workspace_id, mixed parents, parentless rows, disabled direction and direction-change rejection. This does not yet replace the full integration test against the applied draft. If product policy requires contact-level direction assignment, a separate explicit grant is required; do not infer it from `account_id` alone.

## Required tests before enabling these modules

- A delivery project cannot reference an offer from a different direction.
- A delivery project cannot reference an offer not authorized for its workspace under the selected sharing model.
- A workspace cannot see or attach offers from a direction that is not enabled for it.
- A touchpoint's account/contact parents must resolve to the same workspace.
- A touchpoint's `direction_id` must be enabled for the derived workspace; the focused trigger contract and full migration integration contract must both pass.
- Cross-workspace and cross-direction negative tests must run against the actual draft migration output in ephemeral PostgreSQL 17 and then an isolated Supabase Preview project.

## Release decision

**NO-GO for tenant-enabled delivery-project and touchpoint flows** until the above ownership semantics and tests are complete. Keep tenant flags off. Production remains unchanged.
