# KAPAY Revenue OS — competitive benchmark and product direction

Research date: 2026-12-07

## Executive decision

Do not position KAPAY as a clone of one affiliate tracker. Build a modular Revenue Operations OS for solo operators, small agencies and emerging digital businesses: CRM + sales pipeline + delivery + partner/affiliate monetization + tracking/attribution + profitability analytics in one workspace.

There is no defensible claim that one vendor is the best across all these jobs. The strongest products lead in different layers:
- impact.com is the strongest broad partnership-management benchmark in G2's Fall 2026 category summary (G2 Score 98; more than 2,000 reviews reported there), with partner discovery, tracking, reporting, payouts, fraud scoring and forecasting.
- PartnerStack is the clearest B2B SaaS/partner-ecosystem benchmark: partner recruitment, onboarding journeys, enablement, full-funnel pipeline analytics, event-based commissions and payouts.
- Trackdesk is the most relevant operational affiliate-tracking benchmark for a lean product: S2S and multiple tracking methods, offer/campaign controls, commission models, fraud controls, multi-currency payout rails, APIs/MCP and no-code integrations.

These are feature and positioning benchmarks, not a claim that KAPAY already matches their scale, trust, integrations, fraud detection or payment infrastructure.

## Competitor benchmark

| Product | Strongest reference capability | Product lesson for KAPAY |
|---|---|---|
| impact.com | Broad partner types, discovery, tracking, fraud scoring, attribution, forecasting and payment workflows | Build partner lifecycle and risk controls as first-class capabilities, not just link generation |
| PartnerStack | B2B SaaS partner ecosystem, recruitment, onboarding, enablement, pipeline/revenue attribution and commissions | Treat partners as managed relationships connected to CRM, deals and revenue |
| Trackdesk | Affiliate tracking, S2S postbacks, multi-method attribution, offer caps, fraud prevention, commission models, APIs and integrations | Tracking and conversion ingestion must be reliable, testable, idempotent and auditable |
| Awin | Large publisher/advertiser network and discovery | Network access is a separate growth moat; do not pretend an internal CRM is a publisher marketplace |
| FirstPromoter / Rewardful / Tapfiliate | More focused SaaS affiliate tracking and subscription/referral use cases | Offer a simple starter path for SaaS and digital products before expanding into enterprise partner operations |

## Evidence and sources

- G2 category report, December 2026: reviewer profiles, rated feature priorities, leading products and comparative scores: https://www.g2.com/categories/affiliate-marketing
- G2 2027 comparison guide (published October 27, 2026): impact.com, Awin, PartnerStack, Trackdesk, Influential, UpPromote, Tracknow and Phonexa: https://learn.g2.com/best-affiliate-marketing-software
- impact.com platform positioning and partner coverage: https://impact.com/performance/
- impact.com published pricing tiers and enterprise capabilities: https://impact.com/integrated-platform-prices/
- PartnerStack partner ecosystem and platform features: https://partnerstack.com/
- PartnerStack affiliate capabilities: https://partnerstack.com/platform/affiliates
- Trackdesk integration architecture: https://help.trackdesk.com/en/articles/11969339-introduction-to-integrations-in-trackdesk
- Trackdesk tracking, commission, API and AI capability overview: https://trackdesk.com/

## What customers value in the category

G2's December 2026 category material places activity tracking, affiliate network, commissions/payouts, cookieless tracking and customization among the highest-rated feature areas. It also highlights scattered data, attribution confidence, payout delays, ease of setup and reporting flexibility as recurring selection concerns.

Implication: KAPAY's core product quality must be measured by the correctness of the event chain and time-to-first-useful-result, not by the number of menu items.

## Recommended product principles

1. **One workspace, clear ownership.** Every account owns its CRM, campaigns, links, events and financial projections. Organization/team access is explicit and role-based.
2. **One event ledger.** Every click, conversion, status transition and commission has a traceable source, immutable event identity, timestamps and audit history.
3. **Attribution before automation.** Reliable click IDs, S2S postbacks, deduplication, conversion reversals, attribution windows and fraud controls precede automated financial actions.
4. **Profit, not vanity metrics.** Show revenue, commission, traffic spend, refunds, fees and net contribution by currency and attribution source. Never combine currencies without an explicit FX rate and timestamp.
5. **Safe-by-default finance.** Commission approval and payout preparation are separate from money movement. Real payouts require permissions, reconciliation, audit and explicit confirmation.
6. **Modular workflows.** CRM, sales, delivery, affiliate, content, analytics and finance are connected but independently switchable.
7. **AI as an operator with approvals.** AI can summarize, recommend, draft and prepare actions. Sensitive actions require human approval and an audit trail.
8. **Free-first onboarding.** New users see a seeded synthetic scenario and can keep, remove or restore it. Demo data is never counted as actual business performance.

## Strategic differentiation

KAPAY should compete on the combination of:
- a practical CRM and operations layer for small teams;
- affiliate and partner tracking with an explainable attribution chain;
- a single view from lead to delivery to monetization to contribution margin;
- an isolated, interactive demo scenario that teaches the product at signup;
- modular, low-cost deployment and transparent limits.

Do not claim parity with impact.com or PartnerStack's partner marketplaces, Trackdesk's fraud stack, or their payout networks until KAPAY has implemented and independently tested equivalent capabilities.

## Priority roadmap

### P0 — account and data foundations
- Introduce explicit tenant/workspace ownership for every operational record.
- Replace shared/global edit assumptions with tenant-scoped RLS and workspace membership roles.
- Add onboarding, demo seed, restore/delete, and sample-to-real conversion path.
- Establish audit events and consistent status dictionaries.

### P1 — trustworthy affiliate event engine
- Harden click redirect and S2S conversion intake.
- Validate provider signatures, replay protection, idempotency, rate limits and bot controls.
- Build deterministic attribution and reconciliation tests.
- Keep finance ledger and payouts read-only until approval and audit requirements are satisfied.

### P2 — monetization operations
- Partner portal and partner onboarding.
- Commission rules (CPA, CPL, RevShare, recurring, hybrid), hold periods, reversals and approval queue.
- Campaign budgets and expense capture; net contribution reporting by currency.
- Export-ready payout preparation without initiating payments.

### P3 — automation and intelligence
- Rules and scheduled workflows with retries and audit.
- AI analyst for anomalies, source/offer recommendations and workflow drafting.
- Human approval gates for write actions, finance and external publishing.
- Connector catalog, API and webhooks.

## Current implementation gap

The existing Supabase policy model is direction-membership-centric. New user registration currently creates a profile but does not provision a self-service tenant or direction memberships. Some CRM tables are shared to authenticated users and direction-scoped editing depends on privileged roles. This is not yet a complete self-service multi-tenant SaaS foundation.

The demo workspace now uses one shared, versioned, read-only template graph plus one per-account assignment row. The registration trigger stores the auth.users registration timestamp and pins the user to the current template version. New signups receive the latest published snapshot; existing accounts retain their assigned version. This avoids duplicating sample entities and does not copy private data between users. The next architectural milestone remains tenant/workspace ownership and membership/RLS design, reviewed against every current table before rollout.
