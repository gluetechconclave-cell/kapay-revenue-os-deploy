# Affiliate catalogue ownership and workspace enrollment

**Status: architecture decision + isolated contract draft. Review-only; not deployed.**

## Decision

Adopt a **verified shared reference catalogue + explicit workspace-local offer enrollment** model.

Do not treat the current `affiliate_networks`, `affiliate_advertisers`, `affiliate_programs`, `affiliate_offers`, or `affiliate_payout_routes` rows as global reference data. Their existing `direction_id` is not proof of workspace ownership, and the current schema does not provide reliable provenance for reclassifying them as globally shareable. Preserve all legacy rows unchanged until an owner supplies evidence.

### Target entities

1. `affiliate_catalog_offers` — platform-maintained, provider-sourced reference records. Only verified and explicitly published records are visible to authenticated users. No workspace-specific affiliate URL, account identifier, credentials, negotiated rate, tax data, or private notes.
2. `affiliate_workspace_offers` — a workspace's enrollment/activation of a catalog offer, or a workspace-only custom offer. It stores a snapshot of terms accepted by that workspace, its private affiliate URL, state, direction, and a nullable reference to a verified catalog record.
3. `affiliate_campaigns.workspace_offer_id` — new campaign binding. Workspace ownership is established by the enrollment row, not by a global catalogue record.
4. Tracking links, clicks, conversions and commissions carry the workspace offer identity (or derive it through the campaign) and are constrained to the same workspace with composite foreign keys.
5. `private.affiliate_legacy_offer_mappings` — optional, privileged mapping ledger for explicit legacy resolution. Every mapping requires evidence and an operator identity. No automatic mapping or backfill.

### Why this model

- A global catalogue is useful for discovery and deduplication, but a programme's terms and tracking URL can differ by publisher account, geography, contract, and date.
- Workspace enrollment is the commercial/legal boundary: each workspace controls its own application, approval, terms snapshot, link, pause state, and attribution.
- A catalogue record can be removed from public discovery without deleting historical workspace enrollments or financial events.
- Custom offers remain possible without pretending they are globally verified.
- The model supports a future provider sync while preventing an external provider's canonical identity from becoming a tenant authorization token.

## Ownership and access matrix

| Data | Authenticated workspace member | Workspace manager | Service runtime | Public/anon |
|---|---|---|---|---|
| Published, verified catalogue offer | Read | Read | Read/write through controlled sync | None |
| Workspace enrollment and terms | Read own workspace | Read/write own workspace | Controlled ingestion | None |
| Affiliate URL / external account ref | Read own workspace only | Read/write own workspace | Controlled ingestion | None |
| Provider credentials / webhook secrets | Never | Never | Secret store only | None |
| Legacy mapping ledger | None | None | Admin migration only | None |
| Applicant tax residence / personal application details | No team-wide access | No team-wide access by default | Narrow processing only | None |

Use `SECURITY INVOKER` for ordinary database functions. Do not expose secrets through tables, views, logs, or client environment variables. Catalog writes must be restricted to a dedicated ingestion/admin role; workspace users receive SELECT only on the catalogue.

## Migration rules

- Do not infer workspace ownership from `direction_id`, a single active user, `created_by` alone, or the fact that only one workspace currently exists.
- Do not copy all legacy rows into the shared catalogue.
- Do not delete or rewrite legacy offer IDs. Preserve them for historical foreign keys.
- A legacy record is mapped only after evidence establishes both its owner and the intended workspace offer. Record the evidence URL/reference, reviewer, and timestamp.
- During transition, keep legacy `offer_id` columns for historical reads. New campaigns must bind to `workspace_offer_id`; new tracking links and clicks must resolve through that binding.
- Keep `click_ref` globally unique. Provider callbacks do not contain trusted workspace context.
- Never accept `workspace_id`, `direction_id`, offer, or commission facts from an unsigned browser/provider payload as authoritative. Derive tenant context from the server-verified click → campaign → workspace offer chain.

## Affiliate applications and payout data

The current `affiliate_applications` shape combines workflow state with business profile, audience, registration country, and tax-residence details. Split it before enabling team-wide access:
- workspace-visible application case: network/program, status, owner, next action, decision timestamps, redacted evidence reference;
- private applicant details: applicant user, business/tax residence, audience evidence and sensitive form answers, readable only by the applicant and narrowly authorized processing role.

User payout profiles, payout instruments, and tax scenarios remain user-scoped. Workspace roles must not grant access to those records.

## Competitive positioning

The category leaders cover different layers: impact.com and PartnerStack target broader partnership operations and B2B partner motions; Awin/CJ provide network reach; Rewardful/FirstPromoter emphasize simpler SaaS programme management; Tapfiliate and similar tools emphasize self-serve tracking. Public 2026 comparisons repeatedly surface recruitment, tracking/attribution, integrations, commissions and payouts as the core buying dimensions.

KAPAY should not try to win by cloning a single affiliate tracker. Its defensible product direction is a **multi-direction Revenue OS**: one workspace model across acquisition, partner/affiliate operations, CRM, content/campaign execution, analytics and financial reconciliation, with provider adapters as replaceable modules. The practical wedge is a free-first operating cockpit that turns verified partner data into attributable actions and reconciled revenue, rather than a catalogue of disconnected dashboards. Do not claim automated provider recruitment, guaranteed earnings, or integrations until they are implemented and tested.

## Release gates

- [ ] Approve and implement the catalogue/enrollment schema in disposable staging.
- [ ] Establish verified source provenance and publication workflow for shared catalogue records.
- [ ] Define workspace membership/role policies and test cross-tenant isolation.
- [ ] Explicitly map only evidenced legacy records; leave all ambiguous rows unmapped.
- [ ] Split private applicant/payout data from team-visible workflow state.
- [ ] Update campaign, tracking-link, click and postback contracts to use workspace enrollment.
- [ ] Reconcile the atomic postback RPC with the enrollment model and test rollback/idempotency.
- [ ] Run Supabase security/performance advisors and full CI on the final migration candidate.
- [ ] Obtain explicit approval before any Production DDL/DML, backfill, secret setup, provider activation or deployment.

## Sources reviewed (market context, not vendor endorsements)

- Slick Media, 5 Nov 2026, comparison of 11 partnership platforms and their APIs/integration approaches: https://slickmedia.io/articles/partnership-platforms
- MakeSuccessOnline, updated 27 Nov 2026, affiliate software comparison across tracking, payouts, recruitment, pricing and free tiers: https://makesuccessonline.com/best-tools/affiliate-marketing-software/
- Rewardful, 17 Jul 2026, comparison of PartnerStack, impact.com and Everflow: https://www.rewardful.com/articles/partnerstack-vs-impact-vs-everflow
- PartnerLoop, updated 26 Nov 2026, SaaS affiliate software comparison and the distinction between tracking and partner recruitment: https://partnerloop.io/blog/best-affiliate-software-saas

These are secondary market sources; pricing and feature claims must be verified against each vendor's current official documentation before any purchase or integration decision.

## Additional live release findings — read-only audit, 8 Dec 2026

The connected Supabase project is currently `ACTIVE_HEALTHY` on PostgreSQL 17.12.0.002. The following findings were observed through read-only project inspection; none was changed:

- Supabase Auth reports **Leaked Password Protection disabled**. Recommended remediation is to enable it after checking sign-in compatibility and user messaging. This is an Auth configuration change and remains pending owner approval.
- `public.affiliate_payout_routes` has overlapping permissive SELECT policies: `DIR06 editors manage payout routes` is `FOR ALL`, while `DIR06 members read payout routes` is `FOR SELECT`. The advisor flags a performance/policy-composition issue. It is not by itself proof of unauthorized disclosure. A future draft should split INSERT/UPDATE/DELETE editor policies from one SELECT policy preserving the union of intended access.
- `private.direction_memberships` and `private.user_roles` have RLS enabled with no policies. Keep these default-deny; do not add browser policies just to silence the advisor. Their access should remain through narrowly scoped private helpers.
- `user_affiliate_payout_profiles` has unindexed foreign keys on `direction_id` and `network_id`. Add indexes only in a reviewed migration after checking the intended query patterns. The project has little production traffic, so unused-index findings are not a reason to drop indexes now.
- Live Edge Functions `affiliate-click` v1 and `affiliate-postback` v2 are active with `verify_jwt=false`. The click handler accepts GET, resolves a tracking ID from the URL path and writes directly to the live clicks table. The postback handler accepts GET and a bearer token or URL query token, has no provider-specific HMAC verification, and writes conversion and commission in separate requests. Do not treat either as production-hardened for real financial events.

### Remediation sequence

1. Keep current handlers in place only while the product remains in controlled test mode; do not connect real provider callbacks or advertise financial-grade attribution.
2. Build replacement handlers on a staging-only path: POST for partner callbacks, provider-specific HMAC/signature validation, timestamp/replay window, unique provider event receipts, bounded payloads, no URL secrets, no raw PII, and one atomic database transaction.
3. For click ingestion, derive tenant, direction, campaign and workspace enrollment from an active tracking link; never accept those identifiers as trusted request fields.
4. Consolidate payout-route policies and add the two missing FK indexes in separate review-only SQL drafts, with regression tests.
5. Request owner approval before changing Auth settings, applying SQL, rotating secrets, or deploying replacements.

The Supabase changelog reviewed for this stage lists the 2026-10-30 change that new public tables are no longer automatically exposed through the Data API. New catalogue tables therefore use explicit grants and RLS rather than relying on implicit exposure. No change to the project's Data API settings was made.

- Cloudflare Pages React preview project `kapay-revenue-os-react-preview` now includes this feature branch in its preview allowlist; `production_deployments_enabled` remains `false`. This enables a non-production React build on the next branch push without changing the production project.

### Enrollment uniqueness across directions

A workspace may use the same verified catalogue offer in more than one direction. Therefore the enrollment uniqueness key is `(workspace_id, direction_id, catalog_offer_id)`, not just `(workspace_id, catalog_offer_id)`. This preserves one enrollment per offer per direction while allowing separate campaigns and attribution boundaries across the five directions. The PostgreSQL contract now covers both permitted cross-direction enrollment and rejection of a duplicate within the same direction.

### Preview deployment boundary

The existing Cloudflare Pages React preview project `kapay-revenue-os-react-preview` now allows the `feature/affiliate-workspace-ui-v1` branch. Production deployment remains disabled for that project, and the main Production Pages project is unchanged. The preview has no affiliate ingress URL or Supabase staging credentials; tenant UI remains gated until the reviewed schema and RLS contracts are applied.
