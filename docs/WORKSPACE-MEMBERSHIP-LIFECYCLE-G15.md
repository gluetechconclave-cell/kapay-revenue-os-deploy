# G15 — Workspace membership lifecycle

**Status:** review-only database contract and release design. Not deployed.  
**Branch:** `feature/tenant-data-mapping` · PR #11 remains Draft.

## Scope

G15 closes the membership-management gap identified in G14. It defines invitation creation, verified acceptance, role changes, suspension/revocation, audit and final-owner protection. The application permission matrix remains a UI hint; the database is authoritative.

## Lifecycle

- Invitation: `pending → accepted | revoked | expired`.
- Membership: `invited → active → suspended`; a suspended member may be reactivated only by an authorized owner/admin operation.
- Invitations never grant `owner`. Ownership transfer is a separate, explicit, two-step process and is out of scope.
- Membership rows are retained for audit; access revocation changes status to `suspended`, not DELETE.
- Every mutation runs in one transaction and writes an append-only audit event.

## Invitation security

1. A trusted server action authenticates the actor and checks active owner/admin membership. It generates a high-entropy one-time bearer token and sends the invitation using an approved delivery channel.
2. Only a SHA-256 token digest is stored. Raw tokens must never be logged, persisted in audit, returned by a database RPC, or committed.
3. The database invite operation accepts a normalized recipient address, non-owner role, token digest and bounded expiry. It does not reveal whether the address already has an account.
4. Acceptance requires an authenticated user and a verified Auth email matching the invitation address. The caller supplies the raw bearer token; the database hashes it and compares the digest in constant time where supported by the runtime.
5. Acceptance locks the invitation row, checks pending status and expiry, activates membership and marks the invitation accepted atomically. Concurrent redemption can succeed only once.
6. Repeated, expired, revoked, unknown or mismatched tokens fail with a generic invalid-invitation response. Do not disclose workspace or recipient details.
7. Rate limiting, abuse monitoring, token generation, email delivery and request correlation belong in the trusted edge/server layer. No paid email provider is selected or enabled by this stage.

## Role and membership administration

- Only active owners/admins can invite, change roles or suspend/reactivate members.
- Invitations cannot assign owner. An admin cannot change or suspend an owner or another admin. Owner-only actions against admin roles remain auditable.
- A member cannot change their own role or suspend/remove themselves through the administrative RPC.
- The final active owner cannot be demoted, suspended or deleted. Workspace-scoped transaction locking serializes competing membership mutations before checking this invariant.
- Unknown roles, statuses and workspace IDs fail closed.
- Existing personal financial/tax/payment-profile records remain user-scoped and are not exposed by membership management.

## Audit contract

Append-only events record workspace, actor, target member, invitation ID, action, before/after role and status, reason code and timestamp. Do not store raw tokens, token digests, full invitation URLs, unnecessary email copies, or arbitrary client-supplied JSON. The audit table is not directly writable by browser roles.

## Cache and session behavior

After role/status mutation, the client must invalidate membership and workspace-scoped query caches and refresh membership from the server. Suspended users must lose RLS access immediately on subsequent database requests; client-side route hiding is not a security control. Long-lived realtime subscriptions and cached exports need explicit revocation handling before launch.

## Release gates

1. Apply the exact draft only to disposable PostgreSQL and verify idempotency/concurrency behavior.
2. Validate invitation delivery and email verification in a real isolated staging project.
3. Test two concurrent owner-removal attempts; at least one active owner must remain.
4. Test duplicate and concurrent token redemption, expiry, revoked token, wrong verified email, unverified email, and replay.
5. Verify admin cannot alter owner/admin roles; owner-only admin changes are audited.
6. Verify RLS denies suspended/invited users and immediately reflects membership changes.
7. Add trusted edge rate limiting, monitoring, email delivery and safe error mapping.
8. Obtain explicit approval before any Supabase migration, secret, email integration or Production change.

## Current boundaries

- SQL remains under `docs/sql/`, outside `supabase/migrations/`.
- No invitation email was sent; no provider or paid service was connected.
- No Supabase schema, Auth settings, secrets, Cloudflare Worker, deployment or Production data changed.
- This package is a contract proposal, not an active invitation feature.
