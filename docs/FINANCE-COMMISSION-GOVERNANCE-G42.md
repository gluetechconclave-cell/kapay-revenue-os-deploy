# G42 — trusted maker-checker, tenant isolation and immutable snapshots

**Status:** isolated PostgreSQL behavioral contract only. Not a migration and not installed in Supabase.

## Security model
- Approval and revocation RPCs are SECURITY INVOKER. Actor identity comes only from `auth.uid()`; callers cannot supply approved_by, revoked_by, workspace or role.
- A private capability helper reads active workspace membership and exact role from a server-owned relation. Browser roles cannot read or mutate that relation.
- RLS is enabled and forced on terms, revocations and calculation snapshots. Approval is restricted to owner/admin; operator cannot approve. Read scope is active membership in the row's workspace.
- The terms trigger rejects self-approval, missing evidence digest, retroactive approval and any mutation after approval. Approval is idempotent for repeated requests.
- Revocation is append-only and tied to an approved version; it records the authenticated actor.
- Calculation snapshots bind workspace, conversion and exact terms version; snapshots are immutable and preserve the G34 adjustment policy.

## Contract coverage
- Two workspaces; owner, admin, operator and analyst identities.
- Workspace A cannot read workspace B terms through RLS.
- Creator cannot approve own terms; operator cannot approve; independent owner/admin can.
- Repeated approval returns already_approved.
- Revocation requires approver capability and remains append-only.
- Snapshot update/delete are rejected.
- The two-session race harness now exercises the same essential controls as the SQL contract: authenticated JWT subject, SECURITY INVOKER approval RPC, membership-derived owner/admin capability, forced RLS, independent actor provenance, immutable approval and row-lock serialization. A test-only trigger delay widens the concurrent window.

## Multi-entity access validation
- The G41 synthetic fixture is validated across all 17 categories and two workspaces.
- Active workspace is treated only as a query scope: a user sees rows only when they have a membership in that workspace; switching scope does not grant membership.
- Owner/admin/manager/operator can write operational records; analyst and finance_viewer are read-only.
- Clicks/conversions remain server-ingested; commission/payout ledger rows are never directly writable by workspace roles.
- Finance viewer is modeled as aggregate-summary access only, not raw financial rows or personal payout data.
- Synthetic event records are excluded from ledger semantics; forecast commissions and payouts remain non-payable.

## Deliberate limits
- Synthetic auth.uid() claims run in disposable PostgreSQL; this does not prove hosted Supabase JWT, Auth, PostgREST or hosted RLS behavior.
- The fixture validator checks a permission model and membership scoping, not actual React component rendering or live browser authorization. Operator assignment-level record restrictions still require a dedicated assignment fixture and hosted RLS tests.
- This is not a complete deployable migration. The final schema still needs a reviewed workspace/program/offer FK model, role-delegation policy, grants review and Supabase-compatible staging verification.
- No payout execution, commission ledger write, provider callback, live DB or Production change occurs.
