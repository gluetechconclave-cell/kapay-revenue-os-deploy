# G46 — workspace role parity in React mutation controls

**Status:** implemented in the React feature branch; UI capability hints only. Server-side RLS remains authoritative.

## CRM and sales controls

- Accounts and contacts require full `crm.write` for both creation and editing. Operators remain read-only here because the live ownership/assignment mapping for those tables has not been proven.
- Leads and opportunities require full `sales.write` for creation and full editing.
- Leads and opportunities may expose edit-only controls to operators with `sales.write.assigned`, but only when the separate `operatorAssignmentReady` flag is true.
- `operatorAssignmentReady` is true only when both `VITE_ENABLE_TENANT_DATA=true` and `VITE_ENABLE_OPERATOR_ASSIGNMENT_UI=true`. The latter is a separate rollout gate and remains disabled until real-table assignment semantics, insert/update policies and staging tests are approved.
- Operators never receive general create controls through CRM/sales forms. This avoids assigning ownership based on untrusted browser-supplied values.
- Edit submit handlers re-check the capability; a hidden or stale form cannot bypass the UI gate.
- Analyst and finance_viewer remain read-only for operational records.

## Operations and monetization

- Tasks, delivery projects and activities use `operations.write`; the role matrix permits operators to work in the operations module.
- Advertiser, offer, campaign, tracking-link, partner application and partner content configuration uses `modules.configure`; only owner/admin have this capability in the current role matrix.
- Analytics and financial summaries remain read-only. Commission approval, payout execution, personal financial data and destructive delete are not exposed as ordinary workspace actions.

## Tests

- `workspaceUiAccess.test.ts` verifies legacy compatibility when workspace mode is disabled, full-write roles, assigned-only capability only after the assignment rollout flag, read-only analyst/finance_viewer and owner/admin monetization configuration.
- Leads/opportunities component tests verify the operator remains read-only before the dedicated assignment flag and receives edit-only controls after it is enabled.
- Existing account/contact component tests remain full-write-only; the test suite verifies no accidental permission widening.

## Limits

- This does not implement assignment selectors or prove assignment provenance on every production CRM/sales table.
- The generic G45 SQL contract is not installed. Hosted Supabase RLS, real schema mapping and two-user browser tests remain release gates.
- No live schema, data, secrets, deployments, Production or paid services changed.
