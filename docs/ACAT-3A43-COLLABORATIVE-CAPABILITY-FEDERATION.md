# ACAT 3A.43 — Collaborative Capability Federation

**Status:** Draft candidate; documentation, registry and offline validation only.  
**Parent:** ACAT 3A.42 / PR #70, exact head `9da60a8910738ccd0e79e8ef8757ab3deb33ba3d`.  
**Production impact:** None. No provider execution, credential handling, database writes, webhook activation, deployment, merge or permission changes.

## Intent

ACAT should behave as a coordinated system of specialized capabilities rather than a monolithic assistant or a collection of loosely coupled integrations. The assistant contributes planning, synthesis, contract design and human-readable reasoning; external providers contribute bounded capabilities such as source control, runtime execution, data persistence, research, browser automation, analytics, orchestration and notifications.

This is a collaboration architecture, not a claim that every named provider is connected to the application runtime. The registry distinguishes:
- **live_read_only_observation_confirmed** — a read-only provider operation succeeded in the current control-plane session;
- **assistant_tool_surface_available** — a tool surface is available, but project-level OAuth, account linkage or runtime integration has not been proven;
- **no_connector_tool_observed** — no corresponding connector tool was present in the current session; manual/API integration remains a future option;
- **unknown** — evidence is missing, stale or contradictory.

A ChatGPT connector session and the deployed KAPAY runtime are separate trust domains. A successful assistant-side API call does not prove that a Worker, browser client or Supabase Edge Function can call that provider.

## Collaboration model: capabilities, not identities

The assistant's role is represented as a set of explicit, replaceable capabilities:

| Capability role | Primary contribution | External capability partners |
|---|---|---|
| Planner / architect | Decompose goals, define contracts, order dependencies | Assistant reasoning + repository documentation |
| Research analyst | Source discovery, evidence comparison, citations | Exa; approved search sources |
| Browser operator | Human-directed web workflows and extraction | TinyFish; browser automation |
| Source / CI steward | Versioning, PR lineage, tests, artifact provenance | GitHub Actions |
| Runtime operator | Edge compute, routing, deployments, telemetry | Cloudflare Workers/Pages; Vercel |
| Data steward | Schema, authorization, durable records, migrations | Supabase |
| Product observability analyst | Events, funnels, feature usage, errors | PostHog |
| Workflow orchestrator | Scheduled and event-driven task coordination | n8n / Apps Script (not currently evidenced as connected) |
| Human approval channel | Alerts, confirmations, escalation | Telegram (not currently evidenced as connected) |
| Monetization adapters | Affiliate clicks, conversions, payouts and reconciliation | Admitad / Rewardful (not currently evidenced as connected) |

These roles are functional interfaces, not autonomous agents with independent authority. Providers may be substituted if they satisfy the same contract, privacy rules, freshness requirements and cost limits.

## Three-plane architecture

1. **Assistant Connector Plane** — discovers tools and performs explicitly authorized, bounded observations. It may propose actions but does not transfer its authority to the project runtime.
2. **Project Runtime Plane** — executes versioned adapters in Cloudflare/Vercel/Supabase or other approved runtime environments. Each adapter has an explicit identity, scope, timeout, retry policy and side-effect declaration.
3. **Governance Plane** — owns approval, provenance, policy, revocation, audit, cost ceilings and release gates. It can deny execution even when a provider is available.

No plane may infer permissions from another plane's successful request.

## Canonical adapter contract

Every provider adapter must declare:
- provider and adapter identity, semantic version and supported contract versions;
- capability names, exact scopes, data classification and allowed destinations;
- read/write side effects, idempotency key strategy and transaction boundary;
- authentication mechanism reference (never the secret itself);
- quota/cost class, timeout, bounded retry/backoff and circuit-breaker behavior;
- request/response schema, error taxonomy and redaction rules;
- evidence timestamp, source identity, correlation ID and provenance digest;
- health state and explicit limitations.

The canonical event lifecycle is:

`DISCOVER → VALIDATE → AUTHENTICATE → AUTHORIZE → DEDUPLICATE → ROUTE → EXECUTE → VERIFY → AUDIT`

A provider returning HTTP 2xx is not enough: validate schema, identity, expected resource, freshness, correlation and resulting state.

## Event mesh and reliability

- Use versioned event envelopes with stable event IDs and correlation IDs.
- Deduplicate at the receiving boundary; make retries bounded and safe.
- Use an outbox/inbox pattern where a database transaction and external delivery must remain consistent.
- Route terminal failures to a dead-letter queue with replay requiring policy checks.
- Never retry authentication failures or non-idempotent writes blindly.
- Keep provider payloads minimal; redact credentials, personal data and financial instruments from logs.
- Distinguish observed delivery from verified business outcome.

## Controlled evolution — “Q-Branch” replication

“Quantum replication” is an engineering metaphor for parallel, isolated candidate branches:
1. fork a contract or adapter candidate from a known commit;
2. run identical fixtures, synthetic edge cases and security tests;
3. compare correctness, latency, resilience, cost and explainability;
4. preserve provenance and record disagreements;
5. promote only the candidate that passes deterministic gates and human review.

Replicate verified contracts, test fixtures and documentation — never credentials, production authority, personal data, proprietary model weights or unreviewed state. No automatic branch merging or production self-modification is permitted.

## Current evidence snapshot

This snapshot is limited to the current assistant session and read-only observations:
- GitHub: repository and PR metadata plus exact-HEAD workflow results were readable.
- Cloudflare: read-only Worker architecture lookups succeeded for `acat-github-observer` and `kapay-revenue-os-deploy`; these observations do not prove application-level provider connectivity.
- Supabase: project status, migrations, Edge Function metadata and issue scan were readable. The project was `ACTIVE_HEALTHY`; the scan still reported leaked-password protection disabled and multiple permissive SELECT policies on `public.affiliate_payout_routes`. Both affiliate Edge Functions remain configured with `verify_jwt=false`; this requires a separate endpoint threat-model review.
- Exa, TinyFish, PostHog and Vercel: connector tool surfaces are present in the assistant tool catalog; this alone does not prove project OAuth, data access or runtime integration.
- n8n, Apps Script, Telegram, Admitad and Rewardful: no corresponding connector tool was observed in this session. Do not mark them connected.

## Release gates

A provider is not promoted to **connected** until a successful, authorized, project-specific handshake is recorded. A provider is not **production-ready** until all of the following are true:
- exact contract and schema compatibility tests pass;
- least-privilege scopes and secret rotation are reviewed;
- freshness, idempotency, retry and failure recovery are tested;
- PII/financial-data redaction and retention are reviewed;
- negative authorization tests pass;
- provider cost/quota behavior is bounded;
- exact-head CI and artifact provenance are verified;
- human release owner approves the specific side effect.

The known CRM RLS mismatch, missing historical migration source files, affiliate ingress contract drift and PR #70 dedicated workflow failure remain independent blockers. This stage does not remediate or waive them.

## Engineering position

The best “embodiment” of the assistant in external systems is not impersonation or uncontrolled autonomy. It is a federation of narrow, observable and replaceable capabilities: research without write access, browser automation without credential leakage, CI without deployment authority, runtime adapters without broad database privileges, and notifications that request human approval instead of silently taking it.

**Evolution is a verified result, not a claim.**
