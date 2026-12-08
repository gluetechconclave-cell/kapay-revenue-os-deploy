# KAPAY Revenue OS — tenant backfill execution plan

**Status:** implementation plan only; no DDL/DML applied to Supabase  
**Baseline:** live Supabase metadata and aggregate counts, read-only inspection on 2026-12-07  
**Branch:** `feature/tenant-data-mapping`

## Purpose and safety boundary

This document converts the verified ownership inventory into an ordered, reversible migration plan. It is not an executable migration and does not authorize a Production change.

- Do not run a backfill against Production.
- Do not make existing CRM or affiliate rows visible to a second account.
- Do not infer ownership from `direction_id`, a null creator, a global admin role, or a client-supplied workspace ID.
- Do not enable DIR-06 for a new workspace by default.
- Keep all existing RLS policies until additive workspace policies have been tested and compared.
- Preserve user financial and tax data as user-scoped.
- Any live schema change requires a disposable/non-production Supabase test and a separate approval for Production.

## Verified table classification

The current public schema has 30 base tables. The classification below is the intended target boundary, not a claim that workspace isolation is already active.

| Table(s) | Count | Target boundary | Migration treatment |
|---|---:|---|---|
| `accounts`, `contacts` | 2 | Workspace-owned CRM | Backfill to the restricted legacy workspace only after creator and account graph checks; replace broad authenticated read policy only after dual-RLS tests |
| `leads`, `opportunities`, `delivery_projects`, `tasks`, `activities`, `touchpoints` | 6 | Workspace-owned operations | Derive workspace from verified CRM relationships and owner/creator evidence; preserve optional relationships and same-workspace references |
| `offers` | 1 | Workspace-owned commercial catalogue | Keep tenant-private until an explicit share/copy model exists |
| `affiliate_advertisers`, `affiliate_applications`, `affiliate_campaigns`, `affiliate_content` | 4 | Restricted workspace-owned legacy | Assign legacy rows to the restricted workspace; application rows contain business, contact, audience and country/tax-residency information |
| `affiliate_networks`, `affiliate_programs`, `affiliate_offers` | 3 | Restricted workspace-owned legacy | Null creator does not mean public catalogue; preserve graph and allow only explicit reviewed copy-to-workspace later |
| `affiliate_clicks`, `affiliate_conversions`, `affiliate_commissions`, `affiliate_expenses`, `affiliate_payouts`, `affiliate_tracking_links` | 6 | Workspace-owned operational/financial records | Future workspace boundary; currently empty event/ledger tables remain empty and are secured before ingestion; payouts stay non-executable |
| `affiliate_payout_routes` | 1 | Restricted reference data — pending provenance | Do not publish globally until source, licence, accuracy and country/tax sensitivity are reviewed |
| `directions` | 1 | Shared immutable module catalogue | Keep global/read-only; workspace enablement lives in `workspace_direction_access` |
| `profiles` | 1 | User identity/profile | Keep keyed to Auth user; do not duplicate per workspace |
| `user_financial_profiles`, `user_financial_instruments`, `user_tax_scenarios`, `user_affiliate_payout_profiles` | 4 | User-owned confidential data | Keep user-scoped; workspace membership or finance_viewer role must not grant access to another member's legal, tax or payment-instrument details |
| `audit_log` | 1 | Audit history | Preserve legacy rows; add workspace association only for new events or via verified derivation; append-only to browser roles |

## Legacy workspace mapping rules

The current live dataset contained one Auth user at audit time. The proposed restricted legacy workspace is a migration candidate only.

1. Create exactly one personal workspace for that user, with an active owner membership.
2. Assign CRM and sales/operations records only after verifying every applicable `created_by`, `owner_id`, `assigned_to` and relationship edge resolves to that user or to another explicitly approved member.
3. Accounts and contacts must be treated as one connected CRM graph. A contact's workspace must equal its account's workspace. A lead/opportunity/project/activity/task/touchpoint referencing an account or contact must resolve to the same workspace.
4. Rows with no user ownership field must be derived from a validated parent graph, not from `direction_id`.
5. Keep all populated DIR-06 affiliate records in the restricted legacy workspace. The 88-row legacy set is not a public seed catalogue. Do not expose it to new tenants.
6. Preserve all six direction definitions as shared catalogue entries. Module enablement is a separate explicit workspace decision. The existing admin bypass is not evidence that DIR-06 was enabled for the workspace.
7. Do not grant the workspace finance access to any personal financial/tax table.

## Ordered migration dependencies

The exact table/column names and all 87 existing public FK edges are recorded in `TENANT-FOREIGN-KEY-MAP.md`. The rollout order is dependency-based:

### A. Identity foundation

- Create workspace identity tables, private membership helpers and the separate Auth signup trigger.
- Keep the existing `on_auth_user_created → public.handle_new_user()` profile trigger unchanged.
- Verify idempotent provisioning, rollback on failure, owner visibility and denial of cross-workspace access.
- Do not add business-table workspace columns in this step.

### B. Parent entities and CRM

1. Add nullable `workspace_id` to `accounts` and `contacts`.
2. Backfill only verified legacy rows.
3. Add unique `(workspace_id,id)` keys after duplicate/null checks.
4. Validate `contacts.account_id` resolves within the same workspace.
5. Add workspace-aware policies in parallel with existing policies; test non-admin users before changing broad SELECT rules.

### C. Sales and operations

- Add nullable workspace scope to `leads`, `opportunities`, `delivery_projects`, `tasks`, `activities`, `touchpoints` and `offers`.
- Backfill using parent CRM graph and verified ownership fields.
- Enforce same-workspace relationships for account, contact, opportunity and offer references.
- Preserve nullable references where the live schema permits them; do not fabricate parent records.

### D. Affiliate / monetization graph

1. Parent/reference chain: `affiliate_networks` → `affiliate_advertisers` → `affiliate_programs` → `affiliate_offers`.
2. Operational dependants: `affiliate_applications`, `affiliate_campaigns`, `affiliate_tracking_links`, `affiliate_content`.
3. Event and ledger chain: `affiliate_clicks` → `affiliate_conversions` → `affiliate_commissions`; link expenses and payouts to the same workspace.
4. Treat `affiliate_payout_routes` as restricted pending reference provenance; it must not be used to infer ownership or published as a public directory.
5. Keep payout execution disabled. Workspace isolation does not authorize payments.

### E. User-owned, shared and audit records

- Do not add workspace scope to `profiles` or personal financial/tax tables merely to make every table look uniform.
- Keep `directions` shared and read-only.
- Preserve old `audit_log` events. For new events, resolve workspace from the affected entity and verify actor membership before insert.

## Required invariants before any RLS cutover

- Every tenant-owned row has exactly one non-null workspace.
- Every workspace ID resolves to an existing workspace.
- Every owner/assignee/creator with a required user relationship is an active member of that workspace, or has a documented service-actor exception.
- No cross-workspace FK edge exists among tenant-owned records.
- All optional FK nulls remain valid; no orphaned non-null FK remains.
- The 88 DIR-06 legacy records remain restricted to the legacy workspace.
- No personal financial/tax record is readable by another workspace member by default.
- A user in workspace A cannot read, insert, update, delete, export or reference records in workspace B.
- Workspace switching invalidates client caches; RLS remains the authority.
- Signup provisioning remains idempotent and the profile trigger remains intact.

## Backfill validation and rollback

Before a non-production run, capture table counts, null counts, duplicate composite-key counts, all existing FK orphan counts and a stable backup/snapshot.

During backfill:
- Add nullable columns first.
- Backfill in bounded, idempotent batches using a fixed, reviewed legacy workspace ID.
- Stop on any ownership ambiguity, unexpected row-count delta, FK orphan, duplicate key or nonzero cross-workspace relationship.
- Do not set NOT NULL, add composite FKs, or replace existing policies until all checks pass.
- Keep a migration ledger with before/after counts and checksums.

Rollback:
- Before policy cutover, rollback is additive: remove only the newly added constraints/indexes/columns after verifying no application code depends on them.
- After dual-read/write is enabled, first disable the new application path and restore the prior policy set; do not delete workspace rows or business data as a rollback shortcut.
- Preserve a tested database backup and the exact migration commit.
- Production rollout is a separately approved operation after a successful non-production rehearsal.

## Current gate

**Current status:**
- The disposable PostgreSQL identity/RLS contract passes on the current implementation commit. It verifies that a newly registered analyst receives a personal workspace and can also see a workspace where they have been invited.
- The new demo snapshot migration contract passes in disposable PostgreSQL: two users receive separate assignments to the same immutable 17-record template; RLS hides the other user's assignment; browser writes to shared template tables are denied; deleting an assignment can be recovered through the authenticated restore RPC; signup remains non-blocking when no current template is published; anonymous RPC calls are denied.
- The composite foreign-key contract passes: cross-workspace CRM references, cross-workspace affiliate references and cross-direction affiliate references are rejected by database constraints.
- JavaScript validation and browser/endpoint smoke tests also pass on the same commit.
- React TypeScript, ESLint, unit tests and production build pass on the latest implementation commit; Chromium/browser tests are still running.
- The existing Supabase development branch remains failed. A replacement branch has a metered hourly cost, so no paid branch or other paid resource will be created under the current free-only instruction.

**Remaining blocker:** a full migration rehearsal against a real, isolated Supabase non-production project. Until a free isolated database is available, proceed only with code review, React-side preparation, disposable PostgreSQL tests and read-only preflight. No Production migration, RLS cutover or deployment is planned.

## Deployment hygiene finding

Cloudflare Pages is currently configured with an empty build command and repository root (`/`) as the output directory. The repository is public and the Pages project is configured to build all paths. Cloudflare documents that Pages uploads the contents of the configured output directory as website content. Therefore repository-root deployment can expose non-application files (for example Markdown documentation, SQL drafts and test fixtures) as static assets. This audit did not independently verify each path over HTTP, so treat this as a configuration-based exposure risk rather than a confirmed successful download. A fail-closed allowlist builder is now prepared at `scripts/build-pages-site.sh`; it creates `pages-dist/` containing only the two existing public entry pages (`index.html` and `payments.html`) and validates that no other file or directory enters that artifact. The CI validation workflow executes this builder successfully. To activate the isolation, the existing Cloudflare Pages project settings must be changed to build command `bash scripts/build-pages-site.sh` and output directory `pages-dist`. Those Cloudflare project settings were deliberately not changed in this stage because they alter deployment behavior; the current preview and production configuration still uses the repository root.
