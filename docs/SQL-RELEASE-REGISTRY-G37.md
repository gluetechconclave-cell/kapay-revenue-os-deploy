# G37 — SQL release registry

**Status:** inventory and dependency contract only. Nothing in this registry authorizes applying SQL.
**Branch:** `feature/tenant-data-mapping`
**Rule:** only reviewed, versioned migrations may enter `supabase/migrations/`. Files under `docs/sql/` are not migration history and must never be bulk-applied.

## Artifact classes

| Class | Meaning | Handling |
|---|---|---|
| READ-ONLY PREFLIGHT | Catalog/data inventory in a read-only transaction | May be run against an explicitly selected environment after verifying its connection; output is evidence, not approval |
| EXECUTABLE REVIEW DRAFT | Contains DDL/DML but is not approved or staged | Review and test on disposable PostgreSQL/Supabase-compatible fixture; do not apply to live Supabase |
| DESIGN SKETCH / FRAGMENT | Illustrative schema or algorithm fragment, possibly incomplete SQL | Not executable as a whole; translate into a new reviewed migration only after resolving open design decisions |
| CONTRACT TEST | Isolated fixture or two-session behavior contract | CI evidence only; not proof of live Supabase/PostgREST behavior |
| EXISTING MIGRATION | Already part of repository migration history | Preserve order and checksum; do not edit/replay blindly |

## Registry by release layer

| Layer | Source artifacts | Classification | Depends on | Gate |
|---|---|---|---|---|
| Baseline | `WORKSPACE-IDENTITY-PREFLIGHT-READONLY-G12.sql`, `TENANT-BACKFILL-PREFLIGHT.sql`, `TENANT-OWNERSHIP-PREFLIGHT-READONLY.sql`, G27 finance and G9/G11 affiliate preflights; tenant ownership inventory is SELECT-only without transaction control | READ-ONLY PREFLIGHT | Current target DB identity and schema | Save baseline; stop on partial objects, unexpected Auth trigger, ownership ambiguity |
| Workspace core | `WORKSPACE-IDENTITY-CORE-DRAFT.sql`; `WORKSPACE-MIGRATION-PACKAGE-G12.md`; G12 rollback draft | EXECUTABLE REVIEW DRAFT | Baseline; `auth.users`, `public.directions`, existing profile trigger | Validate on Supabase-compatible disposable DB; preserve `handle_new_user()` |
| Membership | G15 lifecycle, G16 read API, G17 invitation list, G18 rate limit, G20 membership audit producers | EXECUTABLE REVIEW DRAFTS | Workspace core; audit read model for G20 | Resolve extension schema, token lifecycle, grants, final-owner and audit invariants |
| Audit | `WORKSPACE-AUDIT-EVENTS-DRAFT.sql`, G20 producers, G21 preflight and G22–G26 producer contracts | EXECUTABLE REVIEW DRAFT + PREFLIGHT + CONTRACTS | Workspace core and membership; producer-specific source tables | Install read model before producers; event catalog and role fields must match; no browser write grants |
| CRM | `CRM-TENANT-ADDITIVE-DRAFT.sql`, `CRM-TENANT-RLS-DRAFT.sql`, CRM post-migration preflight; G23/G24/G25 tests | EXECUTABLE REVIEW DRAFTS + PREFLIGHT + CONTRACTS | Workspace core; verified ownership mapping; parent/child FK map | Add nullable keys, backfill only proven ownership, validate composite FKs, then RLS and two-user tests |
| Touchpoints | `TOUCHPOINTS-TENANT-ADDITIVE-DRAFT.sql`, post-migration preflight | EXECUTABLE REVIEW DRAFT + PREFLIGHT | CRM workspace columns and fully owned parent rows | Derive tenant from parents; prove account/contact workspace agreement |
| Affiliate legacy | G9 ownership preflight, G10 mapping contract, G11 row manifest/governance | PREFLIGHT + CONTRACTS | Workspace core; row-level evidence | DIR-06 100 records remain restricted until individually approved; never infer owner |
| Affiliate catalogue | Campaign/content and tracking-event tenant drafts + their preflights/contracts | EXECUTABLE REVIEW DRAFTS + PREFLIGHTS + CONTRACTS | Workspace core, explicit legacy decisions, tenant-safe advertiser/offer/program/campaign graph | Confirm source provenance and all cross-table keys before exposure |
| Click and conversion intake | G2 click collector, G3 signed gateway, G4 callback auth, G5 inbox, G6 leases, G8 concurrency | Code + DDL REVIEW DRAFT + CONTRACTS | Tenant-owned click table and verified workspace/click relationship; secrets/rate limiter are separate deployment prerequisites | No deployment until provider/security review, HMAC secrets and durable throttling exist |
| Finance ownership/relations | G27 ownership preflight; G28 relationship sketch | PREFLIGHT + DESIGN SKETCH | Explicit ownership provenance and tenant-owned affiliate graph | Personal payout/tax/instrument data stays user-scoped; no guessed workspace |
| Commission terms | G7 terms DDL sketch; G30 terms sketch and tests | DESIGN SKETCHES + CONTRACTS | Finance ownership; workspace-owned program/offer | G7 and G30 are overlapping proposals, not sequential migrations. Reconcile one canonical schema and version resolver before implementation |
| Payout lifecycle | G29 controls, G31 settlement, G32 concurrency fragment and tests | DESIGN SKETCHES + CONTRACTS | G28 tenant-safe payout/allocation model; G30 terms and commission ledger | No money movement. Provider event and payout transitions remain server-side and idempotent |
| Adjustments/reconciliation | G33 refund/chargeback, G34 commission recovery, G35 three-way reconciliation | CONTRACTS + DESIGN DOCUMENTS | Immutable conversion/commission/payout evidence; G31 provider callback; official statement specification | Reconciliation is evidence only; adjustment decisions and financial posting are separate |
| Release control | G36 read-only preflight, dependency graph and readiness | PREFLIGHT + RELEASE DOCUMENTS | All previous layers | Current decision NO-GO for live migration |

## Canonical order

1. Baseline inventory and Auth/profile-trigger verification.
2. Workspace identity core.
3. Membership lifecycle and workspace audit read model.
4. Membership audit producers and rate limiting.
5. CRM additive tenant keys and verified ownership mapping.
6. Composite relationships, constraint validation, then restrictive workspace RLS.
7. Touchpoints ownership derived from verified CRM parents.
8. Evidence-based legacy affiliate mapping/governance.
9. Affiliate catalogue and tracking ownership.
10. Click and conversion event ownership; then callback inbox and leases.
11. Finance ownership and composite relationships.
12. One canonical immutable commission terms model.
13. Payout lifecycle and signed settlement callbacks.
14. Refund/chargeback ledger, commission recovery and reconciliation.
15. Two-user live staging tests, rollback rehearsal, then per-module feature enablement.

The detailed prerequisite graph and GO/NO-GO criteria remain in `RELEASE-DEPENDENCY-GRAPH-G36.md` and `RELEASE-READINESS-G36.md`.

## Existing migration history

The existing dated affiliate migrations and the pre-existing `20261207100000_user_demo_workspaces.sql` demo-snapshot migration are historical repository migrations. The demo snapshot migration is not the workspace identity/tenant cutover and does not authorize tenant isolation. G37 does not rewrite, renumber, reorder, replay or squash any existing migration. Before any future staging migration, compare the live schema and `supabase_migrations.schema_migrations` with repository history and establish the exact applied set. A failed development branch must not be reset as a shortcut.

## Explicit non-actions

- No SQL file was copied into `supabase/migrations/`.
- No existing migration was edited.
- No live database was connected or modified by this registry work.
- No new Supabase branch, provider, secret, Cloudflare binding or paid resource was created.


## G40 canonical commission terms decision

- `docs/FINANCE-COMMISSION-TERMS-CANONICAL-G40.md` resolves the G7/G30 overlap: G30 effective-dated timeline and resolver semantics are canonical, enriched with compatible G7 evidence/calculation fields.
- G7 remains historical design evidence and is not a second migration. G30 is not independently applied as a second schema.
- G41 must produce one complete executable review draft and concurrency/approval/resolver/formula contracts before any staging migration is considered.
- This decision does not change the NO-GO live migration status.


## G41 canonical commission terms and synthetic test graph

- `docs/FINANCE-COMMISSION-TERMS-G41.md` and `tests/finance-commission-terms-g41-contract.sql` extend the G40 canonical model with evidence digest, adjustment policy, minimum basis, maximum commission, currency, precision, future-effective terms, exact offer scope, and revoked-latest no-fallback behavior.
- `tests/fixtures/workspace-multi-entity-g41.json` is a synthetic two-workspace graph spanning all 17 product categories, with multiple entities per category and role coverage. It is validated by `tests/validate-workspace-multi-entity-g41.mjs` in CI.
- Both G41 artifacts are contracts/fixtures only. They do not seed Supabase or Production. The existing 17-record demo snapshot remains unchanged pending workspace-scoped versioned assignment design.
- G41 does not yet authorize staging. Private approval RPCs, RLS/FORCE RLS, trusted maker-checker capabilities, approval concurrency and immutable financial snapshot integration remain hardening gates.


## G42 — maker-checker, RLS and immutable calculation snapshots

- G42 adds docs/FINANCE-COMMISSION-GOVERNANCE-G42.md, tests/finance-commission-governance-g42-contract.sql and a two-session approval race test.
- The disposable contract models SECURITY INVOKER approval/revocation APIs deriving actor identity from auth.uid(), private membership capability checks, forced RLS, independent maker-checker approval, append-only revocation and immutable terms-linked calculation snapshots.
- G42 adds a shared synthetic analyst identity assigned to both QA workspaces; the fixture validator checks active-workspace scoping and read-only role boundaries.
- G42 artifacts remain contracts, not a migration. Hosted Supabase auth/RLS and final-schema race validation remain release gates.


## G43 — React workspace switching and cache isolation

- `react-app/src/features/workspaces/WorkspaceProvider.test.tsx` verifies that switching between two memberships clears all tenant-specific cached queries while preserving the membership cache, and that an unlisted workspace cannot become active.
- `react-app/src/features/workspaces/workspaceDataContract.test.ts` verifies separate user/workspace cache partitions for all 17 product categories.
- This is frontend isolation defense-in-depth, not hosted RLS proof. The tenant-data rollout remains gated pending real Supabase-compatible staging tests.


## G44 — shared identity and workspace-claim RLS contract

- Added `tests/workspace-multi-membership-g44-contract.sql` and `docs/WORKSPACE-MULTI-MEMBERSHIP-G44.md`.
- A shared synthetic user has different roles in two workspaces. The contract verifies RLS based on `auth.uid()` and private active memberships, not the client-controlled active-workspace claim.
- It checks cross-workspace read/insert denial for a non-member, per-workspace role enforcement, immutable workspace identity and FORCE RLS.
- Disposable contract only; hosted Supabase Auth/PostgREST validation remains a release gate.


## G45 — operator assignment-level CRM/sales authorization

- Added `tests/workspace-operator-assignment-g45-contract.sql` and `docs/WORKSPACE-OPERATOR-ASSIGNMENT-G45.md`.
- The disposable RLS contract limits operators to rows assigned to `auth.uid()`, prevents assignment transfer/creation for another user, and uses a composite workspace/assignee FK.
- Manager assignment, analyst read-only, finance-viewer operational denial, immutable workspace identity and FORCE RLS are covered.
- The contract is a policy reference, not a migration; each real CRM/sales table still needs its final hosted RLS test.


## G46 — role-gated React mutation controls

- Added `docs/WORKSPACE-UI-PERMISSION-GATES-G46.md` and shared helper `workspaceUiAccess.ts` with tests.
- CRM/sales mutation controls require workspace-wide write permissions. Operator assigned-only CRM/sales UI stays disabled until assignment semantics are proven for the actual schema.
- Operations mutations require `operations.write`; monetization configuration requires `modules.configure` (owner/admin).
- Legacy mode remains unchanged. UI checks are defense-in-depth only; server RLS remains authoritative.


## G46 — React role/UI parity

- Added `docs/WORKSPACE-ROLE-UI-PARITY-G46.md` and expanded `react-app/src/features/workspaces/workspaceUiAccess.test.ts`.
- Accounts/contacts remain full-write-only for CRM; leads/opportunities expose operator assigned-only edit controls only after the separate `operatorAssignmentReady` flag (tenant data + `VITE_ENABLE_OPERATOR_ASSIGNMENT_UI`). All create actions require full write. Analyst/finance viewer remain read-only.
- Operations writes remain role-matrix controlled; monetization configuration remains owner/admin only.
- UI is not an authorization boundary; hosted RLS validation remains mandatory.


## G47 — CRM/sales assignment mapping

- Added `docs/CRM-SALES-ASSIGNMENT-MAPPING-G47.md` and `tests/crm-sales-owner-mapping-g47-contract.sql`.
- Maps `created_by` on accounts/contacts as immutable creator provenance, not operator assignment; operators remain read-only for those relations.
- Maps `owner_id` on leads/opportunities as candidate assignment and tests operator self-assignment, no reassignment, manager reassignment to same-workspace members and cross-workspace FK rejection.
- Added G47 PostgreSQL contract to the isolated tenant workflow. Disposable contract only; no live migration.


## G48 — live CRM/sales tenant RLS preflight

- Added `docs/CRM-SALES-LIVE-RLS-READINESS-G48.md` and the reproducible read-only SQL `docs/sql/CRM-SALES-LIVE-RLS-PREFLIGHT-G48.sql`.
- Current Supabase audit confirms there are no workspace tables/columns, FORCE RLS is off on the seven audited operational tables, accounts/contacts have broad authenticated SELECT policies, and leads/opportunities are direction-scoped without owner_id assignment predicates.
- The existing three leads and three opportunities each have a non-null owner_id but only one distinct owner value; this does not establish multi-user assignment semantics.
- Security Advisor flags leaked-password protection disabled. Private membership tables have no anon/authenticated table grants, despite the no-policy lint finding.
- G48 is a read-only Production audit and a release NO-GO for tenant rollout; no migration was applied.


## G49 — Supabase advisor audit

- Added `docs/SUPABASE-ADVISOR-AUDIT-G49.md` with current security, performance and health findings.
- Security: leaked-password protection disabled; private membership tables have RLS but no direct anon/authenticated table grants.
- Performance: duplicate permissive SELECT policies on affiliate payout routes; two unindexed FKs on user affiliate payout profiles; 56 unused-index notices retained for workload review.
- Health advisor returned no findings. No settings or schema changes were applied.
