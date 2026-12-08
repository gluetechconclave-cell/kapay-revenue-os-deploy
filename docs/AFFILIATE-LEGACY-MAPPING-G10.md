# G10 — explicit legacy mapping registry and safe catalogue reuse

**Status: design + disposable PostgreSQL contract. Not a Production migration.**

## 1. Decision model

G9 established that the currently populated affiliate records are in DIR-06 and lack trustworthy row-level ownership provenance. G10 converts that observation into a controlled decision process.

Each legacy record must have exactly one mapping decision keyed by (source_table, source_id):
- pending: no target workspace, no reviewer, no access grant;
- approved: requires target workspace, reviewer identity, review timestamp, reason and evidence reference;
- rejected: requires the same decision evidence, but never grants access.

A direction code is descriptive module context, not proof of tenant ownership. Null created_by, null owner_id, a single existing Auth user, or global-admin visibility are not ownership evidence.

## 2. G10 data classification

| Source table | Current rows | Classification | Default handling |
|---|---:|---|---|
| affiliate_programs | 34 | Commercial relationship / provider catalogue | Restricted legacy workspace; copy only after provenance, licensing and sanitization review |
| affiliate_offers | 34 | Commercial terms / offer data | Restricted legacy workspace; copy only after rights and terms review |
| affiliate_advertisers | 9 | Business-confidential advertiser/contact data | Private tenant data; no public catalogue |
| affiliate_networks | 7 | Commercial partner relationship data | Restricted tenant data; publish only a separate sanitized reference copy with rights approval |
| affiliate_campaigns | 5 | Operational campaign data | Private tenant data; never shared by direct row access |
| affiliate_content | 5 | Content and workflow data | Private tenant data unless separately reviewed for publication |
| affiliate_applications | 3 | Confidential application/contact/audience data | Private restricted data; no catalogue publication |
| affiliate_payout_routes | 3 | Payment-route reference candidates | Restricted until sources, accuracy, geographic scope and publication rights are verified |

The table counts are the latest G9 read-only inventory, totaling 100 rows. They are not a claim that all records have been mapped or approved.

## 3. Catalogue architecture

Do not turn live tenant-owned program/offer rows into a globally readable shared table.

Use three distinct concepts:
1. Tenant-owned source record — the operational record in a workspace, protected by workspace RLS.
2. Reviewed catalogue publication — a separately curated, sanitized reference record with source evidence, licence/publication-rights evidence, reviewer and version. It must exclude personal contact details, private notes, campaign performance, payout instruments, private terms and application data.
3. Workspace copy — a new tenant-owned record with a new primary key and remapped dependent IDs. It must not retain a foreign key into the source tenant's live operational graph.

A copy operation must be explicit and idempotent for (target_workspace, catalogue_item, catalogue_version). It copies only allowlisted fields. It never copies click, conversion, commission, payout, personal profile, application, or campaign-performance data.

## 4. Proposed registry fields

The production design should include:
- source identity: source table allowlist + source UUID;
- decision state: pending / approved / rejected;
- target workspace (only after a human decision);
- reviewer Auth user, timestamp, reason and evidence reference;
- publication state and rights-verification evidence, separate from ownership approval;
- immutable decision history / append-only audit event;
- unique source identity to prevent conflicting assignments;
- privileged mapping RPC with no caller-supplied owner override;
- no browser write grants; RLS deny-by-default.

The disposable G10 contract models the core invariants. It is not the final production DDL or a substitute for a full actor/role authorization test.

## 5. Required migration sequence

1. Create the approved legacy workspace identity layer in isolated staging.
2. Inventory every source row and generate pending mapping candidates. Do not set target workspace automatically.
3. A designated data steward reviews provenance and approves/rejects each row or a documented evidence-backed batch.
4. Apply approved ownership mappings only; leave pending/rejected rows inaccessible.
5. Verify every foreign-key edge resolves inside the same workspace.
6. Review publication rights separately from ownership; publish only sanitized reference copies.
7. Test a second workspace can copy an approved catalogue item into a new local record but cannot read or reference the source workspace row.
8. Reconcile counts, audit decisions, and run cross-tenant RLS tests before any cutover.

## 6. Release gates

- Named data steward and explicit approval of the legacy workspace.
- Evidence-backed mapping for all 100 currently inventoried rows, or documented restricted quarantine for unresolved records.
- Separate legal/licensing/source review before any catalogue publication.
- Field allowlist and sanitization specification per catalogue type.
- Composite same-workspace foreign keys for all operational dependencies.
- Two-workspace tests for source isolation, copy idempotency, cross-workspace FK rejection and revoked membership.
- Isolated Supabase staging migration and rollback rehearsal.
- Explicit approval before Production DDL/RLS changes.

## 7. Files and validation

- tests/affiliate-legacy-mapping-g10-contract.sql — disposable PostgreSQL contract: pending mapping cannot be applied, approved mapping requires evidence, rejected mapping cannot be applied, ownership approval alone does not permit publication, and a rights-approved copy is a distinct workspace-scoped record.
- docs/sql/AFFILIATE-LEGACY-OWNERSHIP-PREFLIGHT-READONLY.sql — read-only live inventory query.
- docs/AFFILIATE-LEGACY-OWNERSHIP-G9.md — observed live ownership gaps.

## 8. Field-level publication guardrails from live schema inspection

The 2026-12-08 read-only column inventory confirms that these source tables mix potentially public provider facts with private operational, commercial and personal data. No source field is automatically approved for publication.

### Candidate fields for a separately curated provider reference

- Programs: program_name, website, geo_supported, attribution_model, cookie_days, and commission fields only when independently verified as public/current provider terms. advertiser_name is not automatically approved; it must be checked against public-source evidence.
- Offers: name, category, audience, landing_url and geo_supported only after source rights and factual accuracy checks. Commission fields require an effective date and independent provider verification.
- Networks: name, website and geo_supported may be candidates only when they are public facts and publication rights are established.
- Payout routes: no direct publication from the operational table. Rebuild a sanitized reference entry only after confirming source, date, eligible geography, currency, fees and limitations.

### Always exclude from a shared catalogue

- Advertiser contact_name, contact_email, notes and created_by.
- Application account_email, dashboard_url, application_id, business description, LinkedIn URL, tax residence, audience metrics, decision reasons, notes and next-action workflow.
- Campaign budgets, campaign identifiers, tracking templates, performance context, owner IDs and notes.
- Content notes, campaign links, scheduling workflow and any unpublished creative.
- Offer affiliate_url, internal scores, score_evidence, notes, and any tenant-specific tracking or negotiated terms.
- Program payout_terms, restrictions, evidence_notes, created_by and non-public advertiser relationship details.
- Any personal payout instrument, tax or finance information; these remain user-owned and outside workspace catalogue copying.

These are conservative allowlist candidates, not a blanket authorization. The publication pipeline must copy only explicitly selected fields into a distinct catalogue record, retain source/evidence/version metadata, and support takedown or expiry when verification becomes stale.

No Production DDL/DML, RLS, grants, Auth configuration, secrets, deployments, payouts or paid resources were changed.