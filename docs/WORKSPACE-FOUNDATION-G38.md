# G38 — Workspace Foundation stabilization and UI legal notice

**Status:** source-level hardening and disposable CI contracts; review-only, not deployed.  
**Branch:** `feature/tenant-data-mapping` · PR #11 remains Draft/open/unmerged.

## Scope

G38 consolidates the identity, membership, audit and CRM prerequisites into a releaseable review package. It also restores the expanded legal notice from the original KAPAY Revenue OS interface in the React Preview.

## Workspace identity hardening

- `WORKSPACE-IDENTITY-CORE-DRAFT.sql` now fails closed unless the expected Supabase Auth objects exist: `auth.users`, `auth.uid()`, `public.directions`, `public.handle_new_user()` and the existing `on_auth_user_created → public.handle_new_user()` trigger.
- The original profile trigger is not dropped or replaced. Workspace provisioning remains a separate `on_auth_user_created_workspace` trigger.
- `gen_random_uuid()` availability is checked explicitly.
- Existing G12 contract applies the identity draft twice in disposable PostgreSQL and checks that only the two intended Auth triggers exist, profile creation remains intact, workspace identity is stable, and repeated application does not duplicate tables, policies or triggers.
- The identity SQL remains in `docs/sql/`; it is not a Supabase migration.

## Membership, rate limiting and audit alignment

- G15 now verifies that the Supabase `extensions` schema exists and that `pgcrypto` is installed specifically in that schema before referencing `extensions.digest(...)`. It will not silently assume an extension location.
- G15 retains one-time token-digest storage, verified-email acceptance, role allowlists, owner-preservation guard, advisory transaction locking and append-only membership audit.
- G16 remains authenticated POST-only, forwards the caller JWT to PostgREST, and does not use a service-role key. Email delivery remains manual.
- G18 remains a private database rate-limit draft; it is not a substitute for public edge/IP abuse controls.
- G19 audit read model is a prerequisite for G20 producers. Membership producer events are transactional and redact raw invitation tokens, digests and invitation URLs.
- The G15 disposable harness reapplies the G20 producer draft to detect duplicate triggers and exercises invitation, membership, rate-limit and audit contracts.

## CRM tenant boundary

- CRM workspace columns remain nullable during the additive stage. This is deliberately not treated as tenant isolation.
- No legacy owner or workspace is guessed. Existing rows remain inaccessible to a tenant-facing rollout until an evidence-backed mapping is approved.
- Composite foreign keys are only a same-workspace guarantee once workspace IDs are populated and constraints validated.
- Restrictive workspace policies intersect with existing permissive direction policies. The effective policy/grant inventory must be checked on Supabase-compatible staging before cutover.
- The CRM release gate remains: zero null workspace IDs, zero orphan/cross-workspace references, validated composite FKs, correct grants, FORCE RLS, and two-user negative tests.

## Expanded legal disclaimer restored

The exact expanded four-paragraph disclaimer from the original `index.html` has been centralized in `react-app/src/LegalDisclaimer.tsx` and is now used in two places:

1. Authentication/registration screen: full notice is expanded by default.
2. Global application footer: the same full text is available on every route and authentication state, collapsed by default to preserve workspace space.

The old footer inside the authenticated-only `App` route was removed so there is one global footer and no duplicated legal text. The text explicitly covers informational purpose, no public offer under Article 437 of the Russian Civil Code, experimental/demo operation, data/result uncertainty, user responsibility and backups, “as is” operation, and mandatory statutory rights. This notice is not represented as a substitute for a completed privacy policy or legal review.

## CI coverage

The tenant PostgreSQL workflow runs the G38 static guard and the existing disposable contracts, including:
- G12 identity idempotency + preservation of the existing profile trigger;
- G15/G16/G18/G19/G20 membership, rate-limit and audit contract;
- CRM relational and RLS contracts;
- G22–G37 tenant, audit, affiliate and finance contracts.

React quality workflow includes the shared disclaimer component tests and registration/footer placement assertions. CI success proves only the isolated fixtures/build; it is not a real Supabase Auth/PostgREST integration test.

## Remaining NO-GO items

- No free, healthy Supabase-compatible staging DB is available; the existing dev branch remains migration-failed. No additional paid branch is created.
- Real Supabase Auth signup trigger composition and PostgREST schema exposure/grants still need staging verification.
- Real two-account RLS isolation, CRM direction boundary and legacy mapping remain unverified on hosted Supabase.
- G15 last-owner and invitation races need a dedicated two-session staging contract before launch.
- G20 audit producers and G19 read model remain unapplied.
- No SQL draft has been copied into `supabase/migrations/`; no live database, Production, Cloudflare, secret, deployment, financial record or paid resource has been changed.

**Release decision:** NO-GO for live workspace/CRM migration or tenant-facing feature enablement. Continue with disposable tests and source hardening until staging prerequisites are available.
