# G39 — Workspace owner lifecycle concurrency

**Status:** disposable PostgreSQL 17 concurrency contract; review-only, not deployed.

## Purpose

G15 protects the final active workspace owner with a workspace-scoped transaction advisory lock. A sequential SQL contract is not sufficient: two owners could be demoted or suspended concurrently in separate transactions.

## Test

`tests/workspace-membership-owner-concurrency-g39.sh` builds an isolated Supabase-shaped Auth fixture, applies the exact identity and membership review drafts, and creates two active owners in one workspace. It then:

1. Starts session A, suspends owner A and deliberately holds its transaction open.
2. Starts session B while A holds the workspace lock; B attempts to suspend owner B on a separate membership row.
3. Requires B to fail specifically with `workspace_requires_an_active_owner`.
4. Verifies exactly one active owner remains.
5. Verifies the remaining owner cannot be demoted in a subsequent single-session operation.

This is a genuine two-connection PostgreSQL race test in ephemeral CI, not a real Supabase-hosted Auth/PostgREST integration test. The test uses the exact SQL review drafts but synthetic Auth tables and test users.

## Release boundary

- The test does not access Supabase, Production, Cloudflare or user data.
- No migration is added under `supabase/migrations/`.
- No workspace or membership SQL is applied to a live database.
- Hosted staging verification remains a separate release gate.
