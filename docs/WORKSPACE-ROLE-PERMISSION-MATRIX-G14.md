# G14 — Workspace roles and permission matrix

**Status:** application-side permission contract and tests prepared; server enforcement remains the authority.  
**Branch:** `feature/tenant-data-mapping` · PR #11 Draft  
**Rollout:** no Production activation.

## Principles

1. Membership must be active before any workspace permission is considered.
2. The workspace role is returned by the membership RPC; the browser does not accept role overrides from URL parameters, local storage, form fields or user metadata.
3. This matrix is a UI capability hint. It is not an authorization boundary. Every database operation must be independently enforced by operation-specific RLS policies, SQL grants or trusted server-side functions.
4. A selected workspace ID is never proof of membership.
5. Unknown roles and permissions fail closed.
6. Personal payout/tax profiles remain user-owned. No workspace role grants access to another member's personal financial instruments or KYC details.

## Permission matrix

| Capability | Owner | Admin | Manager | Operator | Analyst | Finance viewer |
|---|---:|---:|---:|---:|---:|---:|
| Open workspace context | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| Read full enabled business modules | ✓ | ✓ | ✓ | ✓ | ✓ | — |
| Read finance summary only | ✓ | ✓ | — | — | — | ✓ |
| Read CRM and sales | ✓ | ✓ | ✓ | ✓ | ✓ | — |
| Write CRM and sales workspace-wide | ✓ | ✓ | ✓ | — | — | — |
| Write assigned CRM/sales records | ✓ | ✓ | ✓ | ✓* | — | — |
| Read/write operations | ✓ | ✓ | ✓ | ✓ | Read | — |
| Manage members | ✓ | ✓ | — | — | — | — |
| Configure modules | ✓ | ✓ | — | — | — | — |
| Read operations audit | ✓ | ✓ | ✓ | — | ✓ | — |
| Read finance audit | ✓ | ✓ | — | — | — | ✓ |
| Read security audit | ✓ | ✓ | — | — | — | — |
| Read another member's personal tax/payment data | — | — | — | — | — | — |
| Approve commissions | Separate approval | Separate approval | — | — | — | — |
| Execute payouts | Disabled | Disabled | — | — | — | — |
| Delete operational/financial records | Disabled by default | Disabled by default | — | — | — | — |

* Operator's assigned-record write is a capability contract only. Do not enable it until assignment ownership is represented in the database and the RLS policy checks that assignment. No broad operator write policy is implied.

## Application contract

Implemented in `react-app/src/features/workspaces/workspacePermissions.ts`:

- closed list of six roles;
- closed permission vocabulary;
- fail-closed lookup for unknown roles;
- owner/admin member and module administration;
- manager workspace-wide CRM/sales/operations writes;
- operator operations writes and assigned-only CRM/sales capability;
- analyst read-only access to operational modules;
- finance_viewer finance-summary and finance-audit scope only;
- no ordinary role grants commission approval, payout execution, personal financial data access or delete capability.

Tests in `workspacePermissions.test.ts` cover role membership, admin boundaries, manager/operator distinctions, analyst/finance_viewer restrictions and critical action denials.

## Required server-side parity

Before enabling tenant data:

- Add/verify database helpers that resolve the active membership for `auth.uid()` and the target `workspace_id` on each request.
- Use operation-specific policies: SELECT, INSERT, UPDATE (both USING and WITH CHECK), and DELETE separately.
- Keep operator assignment checks server-side; do not trust a client-provided assignee or `created_by`.
- Ensure finance summary views expose only approved aggregate fields and cannot reveal payout instruments, tax residence, KYC evidence or personal profile data.
- Keep commission approval and payout execution behind separately reviewed, audited server-side workflows; do not expose browser table writes.
- Restrict member role changes to owner/admin, prevent self-escalation, prevent removing/demoting the final owner, and audit every membership change.
- Audit event visibility by domain: operations (owner/admin/manager/analyst), finance (owner/admin/finance_viewer), security (owner/admin).
- Revoke direct browser access to private membership tables; expose only narrow membership RPCs.
- Test role changes and membership revocation against live staging RLS, not only client unit tests.

## Rollout gates

1. Implement and test server-side policy parity in an isolated staging database.
2. Add two-user/two-workspace tests for every role and every operation.
3. Add explicit assignment model before operator scoped CRM/sales writes.
4. Add immutable audit events for invitations, activations, role changes, suspensions, exports and financial state changes.
5. Keep the workspace and tenant-data feature flags disabled in Production until all gates pass.
6. Production enablement requires separate explicit approval.


## G46 UI enforcement status

- CRM account/contact and sales lead/opportunity create/edit controls now require `crm.write` / `sales.write` respectively. The operator's assigned-only CRM/sales capability remains intentionally hidden until the actual assignment field and server RLS mapping are approved; `created_by` is not treated as assignment and `owner_id` is not silently reinterpreted.
- Tasks, delivery projects and activities require `operations.write`; operator retains these operations controls while analyst and finance_viewer do not.
- Monetization configuration forms and mutations require `modules.configure` (owner/admin).
- Legacy mode remains unchanged. These UI gates do not grant or replace server-side authorization.
