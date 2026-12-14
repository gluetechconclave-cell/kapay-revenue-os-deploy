# ACAT 3A.4 — Capability Mesh and Tool-Surface Boundaries

**Date:** 2026-12-14  
**Repository:** `gluetechconclave-cell/kapay-revenue-os-deploy`  
**Mode:** connected-tool inventory + repository/PR inspection + read-only runtime evidence  
**Status:** architecture and governance proposal; no runtime activation or production mutation.

## 1. Executive decision

ACAT should route work by **capability**, not by vendor name or by whichever connector happens to be available in an assistant session. The ecosystem has three distinct planes:

1. **Assistant control plane** — tools available to the assistant through its connected tool surface. They can help inspect, research, draft and operate only within their own connector permissions.
2. **Project runtime plane** — resources actually configured in the KAPAY GitHub repository, Cloudflare account and Supabase project. Only this plane executes the deployed product's application logic.
3. **Governance plane** — the ACAT registry, versioned contracts, approval policy, audit evidence and release process that decide which capability may cross from a candidate into a project environment.

A connected assistant tool is not automatically a connected KAPAY application integration. A successful API call from the control plane does not prove that a Worker, Pages deployment or Edge Function can call that provider. Credentials and permissions must never be copied from one plane to another implicitly.

**Design principle:** one capability contract, multiple replaceable providers, one explicit authority boundary.

## 2. Current assistant tool surface — available capabilities, not project deployment claims

The following tool families are available in the current assistant execution environment. Availability here is not evidence of a user-owned provider account, project-level OAuth grant, KAPAY runtime secret, production endpoint or paid entitlement.

| Tool family | Assistant-side capability | Safe role in ACAT | Project-runtime status |
|---|---|---|---|
| GitHub | Repository, branch, PR, file and workflow operations | Source evidence, change proposals, CI/review ledger | Connected to canonical repository; branch writes are limited to the current Draft workstream |
| Cloudflare | Account, Pages, Workers and deployment inspection/management | Delivery-plane inventory and deployment evidence | Existing Pages/Workers discovered; no new bindings or routes inferred |
| Supabase | Project, Edge Function, schema, migration and log inspection | Operational data-plane evidence and contract reconciliation | Primary project configured; development branch migration gate remains blocked |
| Exa | External search and research | Evidence discovery and provider documentation research | Assistant-side research only; no KAPAY runtime adapter proven |
| TinyFish | Browser navigation and controlled website workflows | User-directed external workflow research and evidence gathering | Assistant-side browser capability only; not a KAPAY worker |
| Vercel | Deployment and application platform operations | Optional future deployment capability assessment | Not a current KAPAY delivery target; do not create a duplicate hosting plane |
| PostHog | Product analytics, events and feature flags | Optional analytics specialist | No KAPAY project connection verified |
| OpenSEO | SEO research, ranking and Search Console-related workflows | Optional acquisition/visibility specialist | No KAPAY project connection verified |
| Automations | Scheduled and recurring assistant tasks | Personal/operator reminders and monitoring workflows | Not evidence of an application scheduler inside KAPAY |
| Binance | Public, read-only exchange market data | Trading-satellite market data only | No project API credential or trading execution proven |
| CoinGecko / CoinMarketCap | Public crypto market data | Cross-source market-data comparison for the trading satellite | No KAPAY Revenue OS integration proven |
| Hyperliquid PnL Auditor | Read-only public account/position inspection | Separate trading-satellite audit | Not a KAPAY CRM/affiliate capability |
| TraderSpy / Trader.AI | Trading signals and backtest research | Separate trading-satellite research/evaluation | No order execution or KAPAY integration proven |

Telegram Bot API, Google Workspace APIs, n8n, Apps Script, affiliate networks and external AI model APIs remain **project candidates** until account ownership, OAuth scopes, credentials, endpoint configuration and successful tests are independently evidenced. Do not mark them connected based on architecture notes, an account sign-up, or the availability of an assistant tool.

## 3. Capability routing model

A future router should accept a task capability, not a provider-specific command. Example capability identifiers:

- `repository.read`, `repository.propose_change`, `ci.validate`;
- `deployment.preview`, `deployment.inspect`;
- `database.read_metadata`, `database.read_business_data`, `database.ingest_verified_event`;
- `research.search`, `research.browser_inspect`;
- `analytics.read_metrics`, `seo.audit`;
- `marketdata.crypto.read`;
- `messaging.notify_owner`, `workflow.schedule`;
- `ai.classify`, `ai.extract_structured`, `ai.draft`, `ai.evaluate`.

Every route decision must be bound to a versioned manifest:

| Field | Purpose |
|---|---|
| `capability_id` | Stable internal task contract |
| `provider_id` / `adapter_version` | Exact implementation selected |
| `environment` | local, test, preview or production |
| `credential_ref` | Secret-manager reference only; never the secret value |
| `allowed_scopes` | Minimum provider permissions |
| `data_classification` | Public, internal, confidential or restricted |
| `budget_ceiling` | Hard cost/quota boundary; zero paid fallback by default |
| `timeout_ms` / `rate_limit` | Bounded resource use |
| `retry_policy` / `idempotency` | Safe delivery semantics |
| `fallback_policy` | Explicitly approved provider list; no silent vendor or price-tier change |
| `evidence_ref` | Tests, source commit, deployment and last verification |
| `approval_state` | Candidate, preview-approved or production-approved |

The router must fail closed if the provider is unavailable, the budget is exhausted, the scope is missing, the schema is incompatible or the evidence is stale. A fallback may be used only if it implements the same contract and is already approved for that environment and data class.

## 4. Provider selection and "best version" evaluation

The system should compare providers on the same fixed evaluation set rather than rely on marketing claims or model identity.

Evaluation dimensions:
- task quality and schema conformance;
- source traceability and factual error rate;
- latency and availability;
- free quota, hard cost and predictable overage behavior;
- privacy, retention and data residency;
- supported auth/signature model and least-privilege scopes;
- rate limits, retries, idempotency and portability;
- operational complexity and exit cost.

A provider wins only for a defined capability and environment. It does not become the universal default. Model/provider selection must be reproducible from a recorded policy version and test report. Paid fallback remains disabled unless explicitly approved.

## 5. Cross-plane security rules

- Assistant connector credentials and project runtime secrets are separate trust domains.
- Never copy secrets from connector context, browser profiles, logs or chat into GitHub files, prompts, frontend variables or another provider.
- Store runtime secrets only in the target platform's secret manager, with per-environment and preferably per-provider separation.
- A read-only connector must not be described as an application integration.
- Browser CORS/Origin checks are not server-to-server authentication.
- Provider webhooks must use the provider's documented signature scheme over the exact raw request bytes before parsing.
- Use bounded timestamp/replay validation where supported and durable event-ID + payload-digest idempotency for financial events.
- Keep click, conversion, commission, payout and refund authority inside the reviewed data plane; AI may classify or recommend but cannot authorize financial state transitions.
- Keep crypto market-data and trading satellites isolated from KAPAY CRM, customer data and affiliate finance. Public read-only market data does not imply trading permission.
- Every cross-plane action carries a correlation ID, actor, environment, capability, approval state and sanitized result.

## 6. Existing PR stack — reuse and dependency facts

The current open Draft work is not one flat branch:

| PR | Head branch | Base branch | Changed files | State |
|---:|---|---|---:|---|
| #13 | `feature/affiliate-click-ingestion-v2` | `feature/tenant-data-mapping` | 10 | Draft, open |
| #16 | `feature/affiliate-catalog-ownership-v1` | `feature/affiliate-postback-atomic-ingestion-v1` | 6 | Draft, open |
| #17 | `feature/affiliate-enrollment-postback-v2` | `feature/affiliate-catalog-ownership-v1` | 1 | Draft, open |
| #18 | `feature/affiliate-enrollment-attribution-v1` | `feature/affiliate-enrollment-postback-v2` | 4 | Draft, open |
| #19 | `feature/admitad-publisher-sync-v1` | `feature/affiliate-enrollment-attribution-v1` | 6 | Draft, open |
| #20 | `feature/admitad-sync-runtime-v1` | `feature/admitad-publisher-sync-v1` | 17 | Draft, open |
| #21 | `feature/affiliate-workspace-ui-v1` | `feature/admitad-sync-runtime-v1` | 101 | Draft, open |
| #22 | `docs/acat-evolution-core-2026-12-14` | `main` | 8 | Draft, open |

PR #21 already contains extensive postback security/atomic-ingestion contracts, Rewardful ledger drafts, concurrency tests, click-ingress compatibility reviews, migration provenance audits and CRM/RLS remediation designs. These artifacts are the preferred source to reuse. They are not deployed merely because they exist in a Draft PR.

Important overlap:
- PR #13 and #21 both modify the Cloudflare click-ingress Worker and tests, plus the affiliate-click core test.
- PR #19 and #20 share the Admitad mapper and workflow files.
- PR #16 → #17 → #18 → #19 → #20 → #21 is a stacked dependency chain; PR #13 is a separate branch based on the tenant-data-mapping line.
- PR #22 is a documentation branch based on `main`; it does not inherit the unmerged code in PR #13–#21.

Therefore, do not implement a second click gateway, a second postback RPC, a second provider ledger or a parallel tenant registry. Reconcile the existing branch stack first. The PRs remain Draft and unmerged; no merge is implied by this document.

## 7. Current affiliate data-plane boundary

The live Supabase functions remain:
- `affiliate-click` v1, ACTIVE, `verify_jwt=false`;
- `affiliate-postback` v2, ACTIVE, `verify_jwt=false`.

The current production postback source accepts GET and a shared token from either Authorization or a query parameter, then performs separate REST writes for conversion and commission. The click function accepts GET, treats Origin as an optional browser control, inserts a non-test click row and redirects. Do not alter either live function as part of this design checkpoint.

The current live `affiliate_conversions` schema has a unique index on `(source, external_conversion_id)` and a separate unique constraint on `(offer_id, external_conversion_id)`. The checked-in legacy handler's `on_conflict=source,external_conversion_id` therefore has a matching unique index in the live catalog; the existence of the second constraint does not establish a schema mismatch. The remaining issues are event authentication, replay/conflict semantics, transaction atomicity, provider identity pinning and end-to-end evidence.

The PR #21 draft atomic ingestion and Rewardful ledger contracts depend on workspace-aware schema and migration provenance that are not yet proven in Production. Keep them in disposable PostgreSQL/isolated preview only until prerequisites are reconciled.

## 8. Delivery sequence

1. Reconcile PR bases, heads, changed-file overlaps and current CI for the existing stack.
2. Recover and verify Supabase migration provenance; resolve the development branch failure without fabricating historical migrations.
3. Prove the current production schema against each draft SQL prerequisite in a disposable database.
4. Reuse PR #14 provider-specific signature helper and PR #21 atomic-ingestion design; add handler-level tests for raw-body verification, replay/conflict, no REST fallback and atomic result mapping.
5. Reconcile PR #13/#21 click ingress against the live v1 contract; keep ingress disabled until its exact caller authentication, rate limits and redirect semantics are verified.
6. Inspect Cloudflare Workers Build failure logs separately from the successful Pages pipeline.
7. Verify project-level Telegram, Google, n8n, AI, analytics and affiliate provider connections one by one using read-only discovery first.
8. Promote only a tested adapter with explicit environment approval. Keep production and paid capabilities disabled by default.

## 9. Measurable maturity gates

| Level | Meaning | Minimum evidence |
|---|---|---|
| L0 — Discovered | Resource or tool exists | Identifier, owner and purpose |
| L1 — Configured | Settings and permission boundaries inspected | Environment, bindings/scopes, secret references |
| L2 — Connected | Authenticated path proven | Sanitized request/response or provider handshake |
| L3 — Contract-tested | Behavior proven under fixtures | Positive, negative, replay, timeout and rate-limit tests |
| L4 — Preview-verified | End-to-end candidate works outside production | Preview deployment + DB/API/UI correlation |
| L5 — Production-approved | Owner approved live use | Security review, rollback, budget, monitoring and explicit approval |

No resource advances a level from a name, account registration, source code presence or assistant-side connector availability alone.

## 10. Engineering position — a governed capability mesh

The assistant's strongest collaboration with external systems is not to impersonate each provider or to accumulate integrations indiscriminately. It is to act as a capability orchestrator: use research tools to discover evidence, GitHub to preserve reproducible changes, Cloudflare to deliver controlled edge and preview surfaces, Supabase to maintain authoritative business state, analytics to measure outcomes, automation to coordinate bounded workflows and AI providers to perform replaceable reasoning tasks.

The project retains authority over identity, policy, business facts, financial state and release. External services supply capabilities; they do not inherit authority. Each successful collaboration must leave behind a versioned contract, test, source reference, sanitized operational evidence and a clear rollback path.

The practical "self-improvement" loop is:

`OBSERVE → COMPARE → DESIGN → TEST → VERIFY → APPROVE → RELEASE → LEARN`

The practical "replication" unit is a reviewed adapter plus schema, tests and runbook—not a credential, customer record, deployed secret or unreviewed runtime.

**Evolution is not a claim. Evolution is a verified result.**


## 11. CI evidence snapshot — exact inspected PR heads

The following GitHub Actions runs were queried against the exact PR head commits listed below. This is CI evidence only; it does not prove provider connectivity, production schema compatibility or release approval.

| PR | Inspected head | Runs | Result |
|---:|---|---:|---|
| #13 | `8c7d6743fad8c7fd3b08f0eacba1cdb6fe3d03ae` | 3 | 3 success |
| #16 | `7d2e698fe3cbe67e4e720f2ff13b79dc87ac2ec0` | 5 | 5 success |
| #17 | `c2a80a12a12711f4d33a896c85a5a604680d7945` | 0 | No workflow runs returned |
| #18 | `9bc6c1137073ac192dbdaa080d13491b8f60d8b9` | 3 | 3 success |
| #19 | `b7eb37379e53ee8bfcade230e80ae32994a0fea0` | 4 | 2 success, 2 failure (affiliate postback function check and enrollment postback contract) |
| #20 | `bac5b9439f5c40d6550a4e18cdbdaa24ac754a4b` | 6 | 6 success |
| #21 | `8a9760b1ebc2bd2197125a98e1ce6304e6840b35` | 10 | 10 success |
| #22 | `13627c90f68e9d2972c0c64b9ac87b856d2f2a83` | 2 | 2 success (ACAT registry validation and application JavaScript validation) |

A successful descendant PR does not erase a failed check on an ancestor PR. Before any merge, reconcile the exact base/head graph, shared files and workflow definitions, then rerun the appropriate checks on the final candidate commit. PR #17 has no returned workflow evidence and must not be described as tested.

**Interpretation:** the PR stack contains substantial passing isolated coverage, but its dependency chain is not merge-ready as a whole. The PR #19 failures, PR #17 missing evidence, migration provenance gap, live-vs-draft schema boundary and provider activation gates remain open.
