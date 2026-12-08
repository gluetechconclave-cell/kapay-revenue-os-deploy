# G46 — workspace role parity in React mutation controls

**Status:** implemented in the React feature branch; UI capability hints only. Server-side RLS remains authoritative.

## CRM and sales controls

- Accounts and contacts use `crm.write` for creation and full editing; `crm.write.assigned` additionally exposes edit controls for operators.
- Leads and opportunities use `sales.write` for creation and full editing; `sales.write.assigned` additionally exposes edit controls for operators.
- Operators do not receive create controls through the general CRM/sales forms. This is intentional until the real tables have a proven self-assignment mechanism and assignment-aware insert policies.
- Assigned-only edit controls require both the role capability and the `tenantDataReady` rollout flag. Until tenant schema and assignment policies are ready, operators remain read-only in CRM/sales UI.
- Edit submit handlers re-check create vs edit capability; a hidden or stale form cannot bypass the UI gate.
- Analyst and finance_viewer remain read-only for operational records.
- The UI does not treat the selected workspace as authorization. Membership role capability comes from WorkspaceProvider and remains only a presentation hint.

## Operations and monetization

- Tasks, delivery projects and activities use `operations.write`; the role matrix permits operators to work in the operations module.
- Advertiser, offer, campaign, tracking-link, partner application and partner content configuration uses `modules.configure`; only owner/admin have this capability in the current role matrix.
- Analytics and financial summaries remain read-only. Commission approval, payout execution, personal financial data and destructive delete are not exposed as ordinary workspace actions.

## Tests

- `workspaceUiAccess.test.ts` verifies legacy compatibility when workspace mode is disabled, full-write roles, assigned-only capability only after tenant readiness, read-only analyst/finance_viewer and owner/admin monetization configuration.
- Leads/opportunities component tests verify the operator remains read-only before tenant readiness and receives edit-only controls after the readiness flag is enabled.
- TypeScript, lint, unit, build and browser CI gates must pass on the current PR head before this package is considered verified.

## Limits

- This does not implement assignment selectors or prove assignment provenance on every production CRM/sales table.
- The generic G45 SQL contract is not yet installed. Hosted Supabase RLS, real schema mapping and two-user browser tests remain release gates.
- No live schema, data, secrets, deployments, Production or paid services changed.
