# G46 — workspace role-gated UI mutations

**Status:** React UI capability gates and tests. Server authorization remains authoritative.

## Rules applied

- Legacy/single-user mode keeps existing controls unchanged while workspace rollout is disabled.
- CRM accounts and contacts: create/edit controls require `crm.write` (owner/admin/manager). Operator controls remain hidden because the existing rows have creator provenance but no verified assignment field.
- Leads and opportunities: create/edit controls require `sales.write`. Operator's assigned-only capability is not exposed until the existing `owner_id` fields are formally mapped to assignment semantics and matching server RLS is tested.
- Operations tasks, delivery projects and activities: create/edit controls require `operations.write`; operator retains these controls, analyst and finance_viewer do not.
- Affiliate advertisers, offers, campaigns, tracking links, partner applications and content: mutation controls require `modules.configure` (owner/admin). Forms are hidden and mutation functions fail closed when the role lacks the permission.
- Every gated form handler also checks the capability before invoking its mutation. This improves UX and defense-in-depth; it does not replace database RLS.

## Implementation

- Shared helper: `react-app/src/features/workspaces/workspaceUiAccess.ts`.
- Unit contract: `workspaceUiAccess.test.ts`.
- Panel controls updated: Accounts, Contacts, Leads, Opportunities, Tasks, Delivery Projects, Activities, Affiliate Management, Affiliate Campaigns/Tracking and Affiliate Partner Content.
- Component tests verify read-only role behavior for CRM, sales and operations panels. The permission helper tests all six roles and legacy compatibility.

## Explicit safety choices

- No attempt is made to infer assignment from `created_by` or from unverified `owner_id` semantics.
- Operator assigned-only CRM/sales writes remain unavailable in the UI until a canonical assignment mapping is approved and applied to the real tables.
- Commission approval, payout execution, personal finance data and record deletion remain unavailable to ordinary workspace roles.
- Feature flags and existing legacy behavior are unchanged.

## Limits

- UI checks are advisory. Direct API calls must still be rejected by final RLS/SQL grants and trusted server workflows.
- Affiliate source tables without tenant ownership remain blocked by the existing fail-closed data contract in workspace mode.
- No live Supabase schema, Production data, secrets, provider integrations, Cloudflare configuration, deployment or paid resource changed.
