# G46 — workspace role-gated UI mutations

**Status:** React UI capability gates and tests. Server authorization remains authoritative.

## Rules applied

- Legacy/single-user mode keeps existing controls unchanged while workspace rollout is disabled.
- CRM accounts and contacts: create/edit controls require `crm.write` (owner/admin/manager). Existing `created_by` provenance is not treated as assignment, so operators remain read-only for these records.
- Leads and opportunities: create controls require `sales.write`; operator assigned-only edit controls use `sales.write.assigned` only after `operatorAssignmentReady`.
- `operatorAssignmentReady` requires both `VITE_ENABLE_TENANT_DATA=true` and `VITE_ENABLE_OPERATOR_ASSIGNMENT_UI=true`. The assignment flag is explicitly `false` in `react-app/.env.example` and defaults off.
- Operator create controls remain hidden in CRM/sales until trusted self-assignment insert rules exist. The existing `owner_id` is not silently reinterpreted as an assignee.
- Operations tasks, delivery projects and activities: create/edit controls require `operations.write`; operator retains these controls, analyst and finance_viewer do not.
- Affiliate advertisers, offers, campaigns, tracking links, partner applications and content: mutation controls require `modules.configure` (owner/admin). Forms are hidden and mutation functions fail closed when the role lacks the permission.
- Gated submit handlers re-check the capability before invoking mutations. This is defense-in-depth, not server authorization.

## Tests

- Shared helper: `workspaceUiAccess.ts`; role matrix and rollout-gate tests in `workspaceUiAccess.test.ts`.
- Leads/opportunities component tests verify that tenant-data readiness alone does not enable operator edits; the separate assignment flag is required.
- Accounts/contacts component tests verify that creator provenance is not treated as an assignment.
- CRM, sales and Operations component tests verify read-only role behavior.

## Explicit limits

- UI checks are advisory. Direct API calls must still be rejected by final RLS/SQL grants and trusted server workflows.
- The G45 assigned-only contract is a generic disposable PostgreSQL test, not an installed policy for the live CRM/sales schema.
- Real assignment mapping, hosted Supabase RLS, two-user browser tests and explicit approval are required before enabling the assignment flag.
- No live Supabase schema, Production data, secrets, provider integrations, Cloudflare configuration, deployment or paid resource changed.
