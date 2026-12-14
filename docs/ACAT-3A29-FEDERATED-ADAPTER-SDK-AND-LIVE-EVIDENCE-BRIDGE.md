# ACAT 3A.29 — Federated Adapter SDK & Live Evidence Bridge

**Status:** Draft candidate; read-only contract SDK and evidence-ingestion boundary.  
**Base:** PR #53, ACAT 3A.28 verified gateway, commit `0945db2f5af7148e9f08b8ec18d80ee2d8bf4b1e`.  
**Branch:** `feature/acat-3a29-federated-adapter-sdk-evidence-bridge`.

## Why this stage

3A.28 can select a provider from normalized evidence and independent assessments, but it does not define a reusable provider-adapter contract or a consistent evidence ingress. 3A.29 standardizes those interfaces without inventing live connectivity or activating provider calls.

## Adapter SDK v1

An adapter manifest declares: provider identity, adapter ID/version, exact capabilities, exact scopes, read-only access mode, free/existing-quota cost class, evidence freshness window and health state. The v1 validator rejects write-capable adapters, paid cost classes, unknown providers, duplicate scopes, missing capability declarations and invalid freshness bounds.

Provider-specific adapters are expected to implement the existing registry methods: `health_check`, `validate`, `execute`, and `normalize_error`. This SDK deliberately does not call those methods or any provider API. A later runtime wrapper must bind each method to provider-native auth, endpoint allowlists, request budgets, cancellation and audit correlation.

## Live Evidence Bridge

The bridge accepts an observation produced by an authorized external control plane. It verifies provider/resource identity, successful HTTP status, request correlation, ISO-8601 observation time and freshness. It then passes only allowlisted fields through the existing `CapabilityAdapter`, which removes unknown payload keys, including credentials and arbitrary customer data.

Evidence remains `observed`; HTTP 2xx, a successful connector response or a valid digest never promotes an adapter to `connected`, `tested` or `production_approved`. SHA-256 is an integrity fingerprint, not a digital signature, provider attestation or proof of origin. Source authentication must be supplied by the authorized control plane and separately recorded.

## Error and recovery semantics

Errors are reduced to safe categories: timeout, rate limited, unauthorized, forbidden, not found, provider rejected, provider unavailable, contract error or unknown. Raw exception text and response bodies are never copied into the normalized report. Only bounded transient classes are marked retryable; authorization and contract failures halt for review. Retry scheduling, idempotency and ambiguous outcome reconciliation remain responsibilities of the existing runtime/outbox contracts.

## Satellite integration map

| Satellite | Adapter responsibility | Evidence boundary |
|---|---|---|
| GitHub | repositories, PRs, workflow/check runs | repository/branch/workflow allowlists |
| Cloudflare | Pages projects/deployments, Worker inventory | separate Pages vs Workers preview semantics |
| Supabase | project health, schema, migrations, Edge Function metadata | no schema/RLS/Auth/secret writes |
| Exa / Context7 | research and technical documentation | source URL, retrieval time, citation provenance |
| TinyFish | authorized browser observations | user-directed workflows, no access-control bypass |
| PostHog | analytics/health signals | aggregate/minimized telemetry |
| n8n / Apps Script | workflow inventory and run status | inventory first, least-privilege scopes |
| Telegram | bot health and approval delivery status | allowlisted chats, no sensitive payloads |
| AI providers | model capability, quota and task result metadata | free-tier-first, hard budgets, redaction |
| Admitad / Rewardful | affiliate event and sync status | signed events, idempotency, reconciliation; disabled until staging proof |

These are adapter targets, not a statement that every service is currently connected. The currently verified tool surface is strongest for GitHub, Cloudflare and Supabase; other satellites remain discovered/unverified unless separate live evidence proves otherwise.

## Q-Branch replication

Lean, Integrity and Resilient adapter variants use the same synthetic fixtures and manifest schema. Variants are isolated; comparison records compatibility, latency class, freshness, error normalization and cost class. Only deterministic, tested contract changes can be promoted. Credentials, tokens, sessions, personal data, customer payloads and production authority are never copied.

## Assistant collaboration and controlled self-improvement

The assistant's role is a federated integration architect: discover API capabilities, translate provider documentation into adapter contracts, normalize authorized observations, compare provider behavior, generate tests and keep documentation current. It is not a substitute identity for a third-party provider, cannot manufacture API permissions, and does not modify its underlying model through repository changes.

The improvement loop is `DISCOVER → CONTRACT → ADAPT → OBSERVE → NORMALIZE → TEST → COMPARE → REVIEW → PROMOTE`. A provider integration becomes `connected` only after authenticated connection evidence; `tested` only after a bounded end-to-end test; and `production_approved` only after owner approval and release gates.

## Non-goals and safety

- no network access or provider invocation from this SDK;
- no credentials, tokens, raw error bodies or arbitrary provider payloads persisted;
- no database writes, webhook activation, worker routes, schedules, OAuth scopes or secret changes;
- no paid provider or paid fallback;
- no automatic reconnect, failover, merge or production deployment;
- no promotion from HTTP success, CI success or digest alone.

3A.29 provides a reusable contract and a validated evidence boundary. It is not yet a live adapter runtime. A future 3A.30 can implement authorized read-only adapters one provider at a time, beginning with existing GitHub/Cloudflare/Supabase connections and reusing their current permission boundaries.
