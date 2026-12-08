# G36 — release dependency graph

**Status:** release design and read-only gate only. No Supabase migration, policy change, secret, deployment or financial mutation.
**Target branch:** `feature/tenant-data-mapping`
**Release scope:** controlled staging first; Production is a separate, explicitly approved change window.

## 1. Dependency order

The order below is a dependency graph, not permission to apply all drafts at once. Every stage requires a clean preflight, a tested rollback, and a separate approval before touching a live database.

| Order | Package | Prerequisites | Exit gate |
|---:|---|---|---|
| 0 | Baseline inventory | A known-good isolated database; current schema, grants, policies, triggers, functions, views and extensions inventoried | Snapshot is reproducible; existing Auth profile trigger and Data API exposure are understood |
| 1 | Workspace identity | 0; identity core draft and signup contract | One personal workspace + owner membership per signup; idempotent; existing `handle_new_user()` trigger preserved |
| 2 | Membership lifecycle | 1; membership lifecycle, read API and rate-limit contracts | Invite/accept/revoke/role changes are verified; no public raw-token storage; final-owner invariant; audit coverage |
| 3 | Workspace audit foundation | 1–2; event catalog and private audit access | Append-only, redacted, tenant-scoped audit; no browser UPDATE/DELETE; event producers tested |
| 4 | CRM / sales / operations ownership | 1–3; complete FK map and owner provenance | Tenant columns, composite FKs, direction boundaries, RLS and two-user isolation verified |
| 5 | Affiliate legacy governance | 1–4; row manifest and evidence-backed mapping review | All 100 DIR-06 legacy rows remain restricted until individually approved; no guessed owner or public catalogue promotion |
| 6 | Affiliate campaigns/content/tracking | 4–5; campaign/content and event drafts | Tenant-safe links and event attribution; server-derived workspace; no browser writes to immutable click/conversion events |
| 7 | Finance ownership and relationships | 1–5; G27/G28 contracts and source provenance | Workspace ownership proven; personal tax/payment instruments remain user-scoped; composite tenant FKs and FORCE RLS reviewed |
| 8 | Commission terms snapshots | 7; G30 terms contract | Effective-dated immutable terms snapshots; existing conversion terms cannot be changed retroactively |
| 9 | Callback inbox and processing | 6–8; G31 inbox, G6 leases and G8 concurrency contracts | Provider identity and HMAC verified; durable idempotency, bounded leases/retries, conflict quarantine and concurrency tests |
| 10 | Payout lifecycle and settlement callback | 7–9; G29/G31 | State transitions and provider callback are append-only/audited; no execution capability until separately authorized |
| 11 | Refund / chargeback ledger | 8–10; G33 | Gross adjustments immutable, provider-event idempotent, reviewer decision separate; no implicit net/gross or FX conversion |
| 12 | Commission recovery | 8, 11; G34 | Uses original immutable commission snapshot; explicit policy and reviewer; append-only signed delta |
| 13 | Payout reconciliation | 10–12; G35 and provider statement specification | Internal payout, verified callback and official statement line match exactly; reconciliation is evidence only |
| 14 | Application enablement | 1–13; live staging RLS tests and browser tests | Enable one feature flag at a time only after real two-user tests; audit UI remains off until its schema and producers exist |

## 2. Ordering constraints

- Workspace identity must precede tenant columns and any workspace-scoped operational writes.
- Membership authorization and audit foundation precede replacing broad CRM policies.
- Ownership provenance and legacy mapping precede any backfill. A direction is a module, never a tenant.
- Finance ownership and composite relationships precede callback finalization, commission snapshots or payout state transitions.
- Provider callback verification precedes inbox processing. Inbox processing precedes settlement reconciliation.
- G33 refund/chargeback events precede G34 commission recovery. G35 reconciliation consumes immutable payout/callback/statement evidence and never executes a payout.
- Demo assignment is best-effort and follows successful workspace provisioning; it must never grant operational access.
- Existing Auth profile trigger `on_auth_user_created → public.handle_new_user()` must be preserved and tested in combination with any additive workspace trigger.

## 3. Explicitly prohibited shortcuts

- Do not apply the entire draft directory as a batch migration.
- Do not infer tenant ownership from email, user metadata, direction membership, first access or row adjacency.
- Do not enable browser access to private membership, inbox, payout, tax or payment-instrument tables.
- Do not expose `service_role`, HMAC secrets, provider credentials or raw invite tokens to the browser, repository or logs.
- Do not convert a successful test against disposable PostgreSQL into a claim of live Supabase validation.
- Do not deploy a click gateway, webhook, provider adapter or payout executor as part of a schema migration.
- Do not change Production, default branch, production Pages project or live financial data under this plan.

## 4. Rollback model

| Failure point | Safe response |
|---|---|
| Before any DDL | Stop; no rollback required |
| Additive identity tables, before data cutover | Roll back only the isolated staging transaction/migration; retain a schema snapshot and verify Auth signup still works |
| Nullable tenant columns/indexes added | Prefer forward repair or a separately reviewed rollback; do not drop populated columns automatically |
| Backfill or mapping | Stop writes, quarantine uncertain rows, restore from verified snapshot only under approved recovery; never reverse a mapping without preserving its decision history |
| RLS/policy cutover | Disable affected feature flags first; restore the exact prior policy set from versioned snapshot; verify anon/authenticated access and signup |
| Callback inbox/worker | Pause intake/claims; preserve raw-body digest and event identity; do not delete or replay quarantined events blindly |
| Financial state transition | Stop processor; preserve append-only event/ledger history; correction must be a new reviewed compensating event, never destructive edits |
| App release | Roll back frontend artifact/feature flag independently; do not roll back database history automatically |

A database rollback script is not yet authorized or supplied. Each actual migration must have a separately reviewed, stage-specific rollback artifact and restore rehearsal before approval.

## 5. Current hard blockers

1. The existing Supabase development branch `main` reports `MIGRATIONS_FAILED`; it is not a trustworthy staging target.
2. A new Supabase development branch was quoted at approximately USD 0.01344/hour. The project is constrained to free resources, so none was created.
3. No real staging database has received the proposed workspace/tenant migrations; disposable PostgreSQL contracts are not a substitute for Supabase Auth, PostgREST, RLS and Edge Runtime integration.
4. The current live schema has no workspace tables or tenant columns. The broad CRM SELECT and direction-agnostic INSERT/UPDATE policies remain a launch blocker.
5. DIR-06 has 100 legacy affiliate records with unclear ownership/provenance. They must remain restricted pending explicit evidence-based decisions.
6. Finance tables have no established workspace ownership keys; personal payout/tax/instrument data must remain user-scoped.
7. No payout/callback provider and official statement schema have been selected.
8. HMAC secrets, production callback endpoints and Cloudflare rate-limit binding are not configured; the gateway remains undeployed.
9. Membership email delivery is not configured; invite links are manual-only in the draft.
10. Audit event producers and read model are not installed in live Supabase.
11. Real two-account Supabase RLS tests, browser-to-RLS integration tests and staging rollback rehearsal remain outstanding.

## 6. Release decision

**Current decision: NO-GO for live migration, staging cutover and Production.** Continue with disposable CI contracts, design review and read-only inventory until a free isolated Supabase environment exists or the owner explicitly approves the documented cost. Production requires a separate explicit approval even after staging passes.
