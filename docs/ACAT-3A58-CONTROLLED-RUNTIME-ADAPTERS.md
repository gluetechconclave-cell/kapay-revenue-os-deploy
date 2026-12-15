# ACAT 3A.58 — Controlled Runtime Adapter Activation

## Intent

Move the satellite adapter layer from declaration-only contracts toward a provider-neutral runtime boundary, without confusing connectivity, authorization, execution, or production approval.

This stage adds deterministic request planning, provider-specific read-only endpoint maps, evidence receipts, response minimization, redaction, in-memory rate/circuit controls, and a transport injection seam. It does **not** ship credentials, make network calls from CI, activate adapters, or claim that a provider API operation occurred.

## Current execution posture

- All adapter manifests remain `enabled=false` under 3A.53.
- The runtime accepts only a validated manifest and a narrowly typed read operation.
- Provider request construction is deterministic and limited to explicitly supported GitHub, Cloudflare, and Supabase read endpoints.
- The default live transport is absent. Live mode rejects disabled manifests before invoking any transport. The only exercised transport mode is explicitly named `synthetic_test`, uses a caller-injected test double, and labels results `synthetic_transport_only`.
- The included test transport is synthetic and never reaches the network.
- No secret values are accepted in manifests, task envelopes, receipts, logs, or test fixtures. Credential references remain labels only.
- A future live transport requires a separately reviewed activation envelope, verified approval/signature, provider-side least-privilege scopes, kill-switch integration, rate/quota limits and rollback evidence. This stage does not pretend those controls already exist.

## Architecture

`TASK ENVELOPE → MANIFEST VALIDATION → ENDPOINT ALLOWLIST → POLICY/APPROVAL REFERENCE → REQUEST PLAN → TRANSPORT BOUNDARY → RESPONSE NORMALIZER → EVIDENCE RECEIPT → AUDIT`

The adapter runtime is subordinate to 3A.52 policy, 3A.55 readiness, 3A.51 task history and 3A.54 delivery planning. It does not create a queue, ledger, trust store, scheduler, database, or competing authorization system.

## Initial satellite capabilities

| Provider | Read capability | Endpoint boundary |
|---|---|---|
| GitHub | Repository metadata, commit metadata, workflow run summaries | `api.github.com`, fixed REST paths only |
| Cloudflare | Pages project metadata and deployment summaries | `api.cloudflare.com/client/v4`, account/project-bound paths |
| Supabase | Project metadata, migration ledger metadata, Edge Function inventory | project management API host, explicit project ID and read-only endpoints |

The endpoint catalog is intentionally narrower than the provider APIs. No generic URL, arbitrary path, caller-controlled host, GraphQL mutation, SQL execution, deployment, secret, log-content, customer-data, or write endpoint is supported.

Exa, TinyFish, PostHog, Vercel, n8n, Apps Script, Telegram, Admitad and Rewardful remain unactivated candidates. Their presence in the tool catalog or architecture documentation is not proof of project-runtime connectivity.

## Runtime safety controls

1. Exact provider/resource/capability/scope binding.
2. HTTPS-only fixed host allowlist; redirects are not followed.
3. GET-only request plan; no arbitrary URL or caller-supplied headers.
4. Bounded timeout and retry budget; retry only transient read failures.
5. Per-adapter in-memory token bucket and circuit breaker. These are process-local safeguards, not durable distributed quotas.
6. Response size ceiling and allowlisted field projection; raw response bodies are not retained in receipts.
7. Secret-like values are redacted before any audit representation.
8. Evidence receipts bind request digest, adapter manifest digest, provider/resource, observation time and normalized payload digest.
9. Missing transport, disabled manifest, stale approval reference, unknown capability, quota exhaustion, circuit-open state or invalid evidence fails closed.

## Status vocabulary

- `planned`: deterministic request has been built; no provider call.
- `observed`: a transport returned a response and the adapter validated it.
- `not_executed`: no provider call occurred.
- `rejected`: policy, manifest, endpoint, quota or runtime guard rejected the request.
- `degraded`: provider transport failed or circuit is open.

A successful unit test with a synthetic transport is not a live provider test. A connected ChatGPT tool is not evidence that a project runtime adapter is connected. A read-only adapter is not production-approved.

## Q-Branch evaluation

Candidate adapters should be evaluated in isolated branches against identical fixtures. Compare endpoint correctness, least-privilege scope, response minimization, redaction, deterministic digests, timeout behavior, transient-failure semantics, rate limiting and circuit recovery. Only verified source, fixtures, documentation and test evidence may be transferred with exact commit lineage. Never replicate tokens, private keys, trust state, customer data or production authority.

“Quantum replication” is used as an engineering metaphor for parallel isolated candidate branches and comparative verification. It does not mean literal model cloning, autonomous self-modification or credential replication.

## Non-goals / blocked operations

No live provider calls, OAuth changes, secret reads/writes, Worker changes, Pages allowlist changes, Supabase migrations/RLS/data writes, webhook activation, queue persistence, production deployment, merge or paid actions.

## Acceptance criteria

- Provider endpoint map is closed and deterministic.
- Unsupported provider/capability/resource combinations fail closed.
- Manifests must pass 3A.53 and remain disabled by default.
- No transport means no execution.
- Synthetic transport tests cover receipt construction, redaction, transient failure, quota, circuit breaker, invalid host/path and response-size ceiling. No real provider transport is shipped or invoked.
- Every result states `authority_granted=false`, `provider_mutations=false`, `production_approved=false`.
- CI executes offline only.
