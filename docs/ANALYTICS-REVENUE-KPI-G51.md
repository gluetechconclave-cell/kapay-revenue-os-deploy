# G51 — Revenue Intelligence, KPI and Five-Direction Analytics Blueprint

**Status:** completed as a product/data-contract blueprint; no analytics dashboard was deployed.
**Branch:** `feature/tenant-data-mapping`
**Release decision:** GO for implementation in isolated staging only; NO-GO for Production analytics activation until tenant ownership and event contracts are proven.

## Product objective

Make KAPAY Revenue OS an explainable revenue operating system, not a vanity-metrics dashboard. Every KPI must answer:
1. What happened?
2. Where did it happen (direction, channel, campaign, offer)?
3. What caused it?
4. What cash or committed revenue resulted?
5. What action should the operator take next?

The five business directions are represented as configurable records in `directions`; this blueprint deliberately does not hard-code direction names or assume their current commercial definitions.

## Live schema inventory (read-only)

The hosted Supabase public schema currently contains 30 base tables. It includes CRM, Operations, affiliate attribution and finance entities, `directions`, `touchpoints`, and `audit_log`. There are no dedicated analytics, metrics, or reporting tables in the inspected public schema. `affiliate_campaigns` carries direction, offer, channel/source/medium, campaign code, budget/currency, dates, status and owner metadata. The existence of these columns does not establish event completeness, conversion attribution quality, or realized revenue.

No row-level business data, customer details, payment instruments, or financial amounts were queried for this audit.

## KPI framework

### Executive revenue cockpit

| KPI | Definition | Guardrail |
|---|---|---|
| Gross attributed revenue | Sum of accepted conversion value | Never label pending/rejected as earned |
| Approved commission | Sum of approved commission snapshots | Immutable terms/version reference required |
| Net contribution | Realized revenue less attributable approved costs | Separate accrued, approved and settled |
| Cash collected | Confirmed settled receipts only | Provider/bank confirmation required |
| Payout liability | Approved unpaid payable amount | Not equivalent to cash balance |
| ROI | (Attributed revenue − attributable cost) / attributable cost | Show denominator and currency; N/A at zero cost |
| ROAS | Attributed revenue / advertising spend | Separate platform-reported from verified revenue |
| Conversion rate | Valid conversions / eligible clicks | Deduplicate events and state attribution window |
| Pipeline value | Weighted open opportunity value | Forecast only; never include as collected revenue |
| Forecast confidence | Historical forecast error by horizon | Suppress when sample size is insufficient |

### Direction scorecard

Every one of the five directions gets the same comparable scorecard:
- Revenue: attributed, approved, collected, recurring (where applicable).
- Acquisition: spend, clicks, qualified leads, CAC.
- Funnel: lead-to-opportunity, opportunity-to-win, click-to-conversion.
- Economics: gross margin, contribution margin, ROI/ROAS.
- Operations: active projects, overdue tasks, cycle time, SLA attainment.
- Quality: refunds/reversals, rejected conversions, duplicate events, missing attribution.
- Momentum: period-over-period trend with absolute delta and percentage delta.

Direction comparisons must be normalized for currency, time window, attribution model, and business model. A weighted overall score is optional and must expose its weights; do not rank unlike businesses using hidden scoring.

### CRM and delivery funnel

Lead → qualified lead → opportunity → won/lost → delivery project → accepted outcome → invoice/receipt (if integrated).

Report stage conversion, median time-in-stage, aging, owner workload, overdue actions, and loss reasons. A CRM status change is not proof of revenue.

### Affiliate and campaign funnel

Impression (only if verifiably collected) → click → deduplicated conversion → validated conversion → approved commission → payable → settled.

Keep platform-reported, internally observed, approved and settled values in separate measures. Enforce idempotency on provider event IDs, explicit attribution windows, currency and timezone normalization, reversal/refund handling, and late-arriving event policy.

## Metric contract and data quality

Every metric definition must include:
- stable `metric_id`, owner, business meaning and formula version;
- source table/event and source-of-truth designation;
- grain (event, conversion, campaign-day, opportunity, payout);
- dimensions (direction, workspace when safely available, campaign, channel, offer, owner, currency);
- event/period timestamps and timezone;
- currency conversion source/rate timestamp if cross-currency;
- status inclusion/exclusion and reversal treatment;
- freshness SLA, completeness threshold and null handling;
- privacy classification, retention and permitted roles.

Required automated data-quality checks:
1. Duplicate provider event/idempotency keys.
2. Orphan click/conversion/commission relationships.
3. Invalid or missing direction/currency/timezone.
4. Impossible status transitions and negative durations.
5. Amount/currency mismatch across conversion → commission → payout.
6. Approved commission without immutable terms snapshot.
7. Settled payout without settlement evidence.
8. Campaign spend exceeding budget threshold (warning, not automatic blocking).
9. Missing/late source data and stale dashboard timestamps.
10. Reconciliation variance between provider reports, internal ledger and confirmed settlement.

## Dashboard experience

1. **Executive Overview:** cash, approved revenue, contribution, liabilities, trend, exceptions.
2. **Five Directions:** comparable scorecards and drill-down.
3. **Acquisition & Campaigns:** spend, UTM, CAC, ROAS, funnel.
4. **CRM & Delivery:** pipeline, conversion, ownership, workload, delivery.
5. **Affiliate & Partner:** clicks, conversions, approval, commissions, reversals.
6. **Finance & Reconciliation:** ledger states, liabilities, settlement evidence; strictly role-gated.
7. **Data Quality & Audit:** freshness, failed checks, reconciliation, actor/action history.
8. **AI Recommendations:** explainable suggestions linked to observed metrics, evidence, confidence and estimated impact.

All dashboards need consistent filters (period, direction, campaign/channel, currency), saved views, export permissions, drill-through lineage and visible “last updated” / data coverage labels. No fabricated data or demo values may appear as live metrics.

## AI operating principles

AI may summarize trends, detect anomalies, propose experiments and draft actions. It must:
- cite the underlying metric IDs, period and data coverage;
- distinguish observation, hypothesis and recommendation;
- show confidence and estimated impact range;
- avoid claims when sample size or freshness is inadequate;
- never alter budgets, campaigns, commissions, tax data or payouts autonomously;
- require human approval for external communication and material business actions.

## Privacy, tenancy and access

- Do not expose customer-level records in aggregate dashboards by default.
- Enforce access in Supabase/Postgres policies and approved server-side aggregation; UI filters are not security.
- Workspace analytics remain disabled until workspace identity, memberships, ownership mapping, composite relationships and live RLS are verified.
- Personal payout/tax/payment data remains user-owned and excluded from shared dashboards.
- Finance viewer receives explicitly approved aggregates only; finance operator/admin permissions must be separate.
- Audit access to sensitive reports and exports.

## Free-first implementation architecture

- Reuse existing Supabase and GitHub; no duplicate backend or paid analytics vendor.
- Start with SQL views/materialized views only after their security-invoker/definer behavior and grants are reviewed.
- For larger volumes, add an append-only event/aggregation pipeline only when measured query cost and latency justify it.
- Use React for dashboards and accessible tables/charts; keep calculations in versioned SQL/domain functions, not UI-only formulas.
- Use existing Cloudflare Pages preview for UI review; do not expose secrets or privileged keys in browser bundles.
- Track free-tier limits, retention and query load. A free-tier limit is not a promise of unlimited operation.

## Staged acceptance criteria

**G51-A — Metric definitions:** product owner approves definitions, currencies, attribution windows and the five direction mappings.

**G51-B — Synthetic staging:** populate only synthetic fixtures; prove formulas, reversals, duplicate suppression, multi-currency and timezone behavior.

**G51-C — Security:** two independent users across separate workspaces; role matrix; direct API/PostgREST tests; verify no cross-tenant leakage and no payout-profile disclosure.

**G51-D — Reconciliation:** compare internal event/commission calculations with fixture source statements; require explainable zero or explicitly bounded variance.

**G51-E — Performance:** representative data volume, query plans, index review, cache freshness and free-tier budget.

**G51-F — Release:** commit-pinned React build, automated tests, accessibility review, preview smoke test and separate written approval before Production.

## Next roadmap

- **G52:** cross-module integration and end-to-end tests, including CRM → campaign attribution → conversion → approved commission → settlement evidence (synthetic only).
- **G53:** release engineering, observability, backup/restore rehearsal, security and accessibility acceptance.
- **G54:** operator handbook, onboarding, reproducible free-tier deployment and public open-core/community contribution model.
- **G55:** controlled pilot, only after all security gates and owner approvals.

## Change log

- Documentation-only G51 blueprint committed to the existing feature branch.
- Hosted Supabase was inspected read-only at schema metadata level; no row-level financial/customer data was queried.
- No migrations, DDL/DML, live analytics views, tracking scripts, event ingestion, budget changes, provider integrations, credentials, payout operations, Cloudflare settings, Production deployment or paid resources were changed.
