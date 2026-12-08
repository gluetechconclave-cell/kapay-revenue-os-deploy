# Account demo snapshots and registration lifecycle

## Data model

## Workspace architecture alignment

**Important before first live application:** PR #9's current draft is user-scoped because the workspace identity layer did not yet exist. The target SaaS model is **one demo assignment per workspace**, not one per member.

- A new personal workspace receives one assignment.
- When more members join an organization workspace, they share that workspace's same 17-record demo snapshot.
- Workspace conversion/ownership transfer does not duplicate the assignment.
- Deleting an assignment removes only the workspace attachment; shared template versions remain immutable.
- The signup workspace trigger must run before demo assignment provisioning. Core workspace provisioning is required for signup; demo assignment remains best-effort.
- The current user-scoped migration and frontend RPC must be adapted to workspace_id before applying any demo migration to live Supabase. It is not yet applied.

KAPAY uses a shared, versioned demo snapshot instead of copying the same demonstration entities into every new user's database rows.

- `demo_templates`: one immutable published snapshot per version, including the scenario economics and version metadata.
- `demo_template_records`: compact, read-only sample graph. The current baseline contains 17 records — one per product category — with stable relationship keys.
- `demo_workspaces`: the current PR #9 draft has one small assignment row per registered user, containing owner_id, template_id, template_version, auth.users.created_at as registered_at, and assigned_at.

A partial unique index guarantees at most one current template. A unique owner constraint guarantees at most one active demo assignment per account. Template/category uniqueness guarantees one seed entity per category in a given version.

## Registration behavior

An AFTER INSERT trigger on auth.users selects the current published template and inserts only a demo_workspaces reference. It does not clone 17 entities or create 85 rows for every signup.

The assignment is idempotent: owner_id conflicts do nothing. The signup timestamp is copied from the auth.users registration timestamp, not generated from a later page visit. Provisioning is best-effort: a missing or temporarily failing demo snapshot does not block the primary account signup; the user can attach the current snapshot later through the authenticated restore action.

## Cross-account and version semantics

The template is shared and immutable/read-only; account data is not shared.

- Every workspace member sees only the template version referenced by that workspace's assignment.
- A new template release is added as a new version and promoted to is_current in a migration.
- New signups receive the latest current version.
- Existing workspaces remain pinned to the version assigned at provisioning; their experience does not silently change.
- The workspace's registered_at, assigned_at and template_version make the assignment auditable.
- No profile, CRM, click, conversion, commission or payout data is copied from one user to another.

This implements "latest committed demo result for the next user" as controlled snapshot versioning, not as transfer of prior users' private data.

## Query and storage optimization

- Per-account sample storage: one assignment row, rather than 85 duplicated rows.
- Shared fixture storage: 17 records per published version, independent of signup count.
- Composite index supports template_id + sort_order reads.
- Unique indexes enforce one assignment per owner and one record per category per version.
- The frontend uses one `get_demo_workspace_bundle()` RPC call to fetch the account assignment, snapshot metadata and its 17 records, avoiding a sequence of table requests.
- The RPC runs as security invoker; RLS limits the assignment and its referenced snapshot to the authenticated owner.
- The browser has SELECT on assigned demo snapshot rows and DELETE on its own assignment only. It cannot write or mutate shared templates.
- Deleting a demo removes only the workspace's assignment. The shared snapshot is retained for other accounts.
- Restoring an assignment attaches the latest current version; it does not copy sample rows.

## Illustrative scenario

The compact 17-record graph links CRM company/contact, lead/opportunity, project/task/activity, advertiser/offer/campaign/tracking, partner/content, synthetic clicks/conversions and a non-payable commission/payout forecast.

Scenario values are fixed educational assumptions: 100 synthetic clicks, 12 conversions, 18,000 RUB modeled conversion value, 4,500 RUB potential commission, 1,500 RUB hypothetical traffic cost and 3,000 RUB model-only result. These are not real activity, ledger entries, payable balances or guaranteed earnings.

## Version publication procedure

To publish a newer snapshot:
1. Add a new row to `demo_templates` with a new immutable version identifier and its scenario JSON.
2. Insert one record per category into `demo_template_records` for that version.
3. Validate all relationship keys and category coverage.
4. In the same migration, set the old current version to false and the new version to true.
5. Do not update or delete previously published versions while accounts reference them.

The migration must include validation queries and tests. Existing accounts remain pinned to their original version.

## Rollout and safety

The migration is prepared on `feature/account-demo-seed`; it has not been applied to the connected Supabase project. Production `main`, existing operational tables and RLS policies have not been changed. Before applying, test signup, restore, deletion, version pinning and two-account isolation in a dedicated non-production Supabase project.
