# G42 — trusted maker-checker, tenant isolation and immutable snapshots

**Status:** isolated PostgreSQL behavioral contract only. Not a migration and not installed in Supabase.

## Security model
- Approval and revocation RPCs are SECURITY INVOKER. Actor identity comes only from auth.uid(); callers cannot supply approved_by, revoked_by, workspace or role.
- A private capability helper reads active workspace membership and exact role from a server-owned relation. Browser roles cannot read or mutate that relation.
- RLS is enabled and forced on terms, revocations and calculation snapshots. Approval is restricted to owner/admin/finance_approver; operator cannot approve. Read scope is active membership in the row's workspace.
- The terms trigger rejects self-approval, missing evidence digest, retroactive approval and any mutation after approval. Approval is idempotent for repeated requests.
- Revocation is append-only and tied to an approved version; it records the authenticated actor.
- Calculation snapshots bind workspace, conversion and exact terms version; snapshots are immutable and preserve the G34 adjustment policy.

## Contract coverage
- Two workspaces; owner, finance_approver, operator and analyst identities.
- Workspace A cannot read workspace B terms through RLS.
- Creator cannot approve own terms; operator cannot approve; independent finance approver can.
- Repeated approval returns already_approved.
- Revocation requires approver capability and remains append-only.
- Snapshot update/delete are rejected.

## Deliberate limits
- Synthetic auth.uid() claims run in disposable PostgreSQL; this does not prove hosted Supabase JWT, Auth, PostgREST or hosted RLS behavior.
- This is not a complete deployable migration. The final schema still needs a reviewed workspace/program/offer FK model, role-delegation policy, grants review and Supabase-compatible staging verification.
- No payout execution, commission ledger write, provider callback, live DB or Production change occurs.
