# ACAT 3A.47 — Event Mesh & Federated Observability Contract

**Status:** isolated candidate; offline contract validation only.  
**Parent:** PR #78 exact HEAD `e3f29fe1029951de3a1ef13c2b6687ce8b80d4c6`.  
**Execution:** not performed. Provider mutations: none.

## Why this stage

3A.45 established evidence alignment; 3A.46 added a deterministic capability planner. 3A.47 defines the interoperable event and operational-signal contracts required before adapters can collaborate reliably. It deliberately does not introduce a live event bus, collector, database, scheduler or provider call.

## Federation boundaries

- GitHub owns source, review and CI evidence.
- Cloudflare owns edge deployment/runtime evidence.
- Supabase owns application data, identity, schema and database authorization.
- Exa and Context7 provide research/documentation evidence.
- TinyFish performs only explicitly authorized browser workflows.
- PostHog may provide minimized product telemetry.
- Vercel provides build/deployment evidence only where configured.
- n8n and Apps Script are prospective orchestration satellites.
- Telegram is a prospective notification/approval surface.
- Admitad and Rewardful require attribution and postback contract reconciliation before use.

The ACAT control plane stores normalized references and decisions, not copies of provider secrets or customer records. Provider availability in an assistant tool catalog is not evidence of application-runtime connectivity.

## Event envelope

The v1 envelope binds event identity, correlation, provider/resource, capability, schema version, occurrence/expiry, idempotency key, data classification and provenance reference. Payload is represented by an opaque reference and digest; raw provider payloads are not accepted by this contract.

Required validation:
- known envelope schema and version;
- non-empty identity and provenance fields;
- valid UTC-compatible ISO-8601 timestamps;
- no future occurrence beyond the supplied evaluation time;
- expiry strictly after occurrence and evaluation time;
- allowlisted data classification;
- digest in canonical `sha256:<64 lowercase hex>` form.

The validator checks an envelope; it does not persist idempotency keys. Durable deduplication requires a separately reviewed storage design and retention policy.

## Delivery and recovery semantics

Every adapter must declare delivery mode, idempotency scope, retryable error classes, bounded backoff, maximum attempts, dead-letter behavior and replay safety. A retry is allowed only for explicitly classified transient errors. Authentication, authorization, schema and policy failures are not retried automatically. Exactly-once execution is not claimed: the system can provide at-least-once delivery with idempotent handling only when the provider contract and durable idempotency store support it.

## Observability signal contract

Operational measurements include availability, p50/p95 latency, error rate, retry rate, queue age, quota headroom and evidence freshness. Each measurement binds:
- provider/resource/environment;
- metric name, unit and value;
- observation window and sample count;
- measured timestamp and expiry;
- provenance reference.

No green status is inferred from absent metrics. Empty samples, stale windows, future timestamps, impossible ranges and unknown units become `unknown` or are rejected. Metrics are descriptive evidence, not authorization to execute.

## Privacy and redaction

Never place credentials, authorization headers, cookies, raw customer payloads, contact details, full query strings or unbounded identifiers in event envelopes, logs or metrics. Redact before persistence and before forwarding to observability systems. Correlation identifiers should be opaque, non-secret and retention-limited.

Cloudflare Worker logging configuration observed previously had query-string redaction disabled. This stage does not change it; remediation requires a separate scoped change and explicit approval after reviewing whether query parameters can contain secrets or personal data.

## Cross-satellite lifecycle

`OBSERVE → NORMALIZE → VALIDATE → CLASSIFY → DEDUPLICATE → ROUTE PLAN → POLICY CHECK → HUMAN APPROVAL → EXECUTE → VERIFY → AUDIT`.

In this stage only the offline `NORMALIZE → VALIDATE → CLASSIFY` contract is implemented. Later steps remain design requirements.

## Q-Branch / "quantum replication"

Parallel branches are isolated candidate implementations evaluated against identical fixtures. Compare contract compatibility, privacy, determinism, failure handling, latency and operational cost. Promote only reviewed and verified changes. This is controlled engineering experimentation, not copying model weights, identities, credentials, customer data or production authority, and not autonomous modification of the underlying model.

## Acceptance criteria

1. Event envelope schema and metrics schema parse as JSON.
2. Offline validator rejects malformed, expired, future-dated, unclassified and digest-invalid envelopes.
3. Metric validation rejects stale/future measurements, impossible values and invalid sample counts.
4. Same valid input yields the same normalized output digest.
5. No network, secrets, persistence, queue, scheduler, provider invocation or writes exist in the validator.
6. CI is green on the exact PR head.
7. Pages Preview, if generated, is not represented as Worker deployment or live provider integration evidence.

## Known upstream blockers retained

- PR #78 remains Draft/unmerged.
- Divergent semantic-knowledge/Q-Branch lineage requires file-level review; no merge/rebase/cherry-pick is performed here.
- Supabase migration recovery and CRM RLS design remain release blockers.
- Worker query-string redaction needs separate review.
- Exa/Context7/TinyFish/PostHog/Vercel tool availability does not establish KAPAY runtime wiring.
- n8n/Apps Script/Telegram/Admitad/Rewardful runtime connectivity remains unverified.
- Legacy `acat-federation-convergence.yml` zero-job failure remains unresolved.

## Explicit non-actions

No production deployment, merge, rebase, migration, RLS or data change, Worker setting update, secret/OAuth change, webhook activation, paid action, payment, customer message or external provider write occurred.
