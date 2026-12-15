# ACAT 3A.30 — Federated Runtime Adapters & Cognitive Mesh

**Status:** Draft / offline protocol evaluator.  
**Base:** 3A.29 Verified Skill Transfer.  
**Branch:** `feature/acat-3a30-federated-runtime-cognitive-mesh`.

## Objective

Define a common fail-closed contract for events exchanged by cognitive satellites and external service adapters. Standardize identity, capability declaration, provenance, correlation, idempotency, expiry, data classification, cost ceilings and review boundaries. This stage validates event envelopes only; it does not connect live services, dispatch events, invoke adapters or create a production message bus.

## Runtime envelope

Every event carries a unique event ID, correlation ID, idempotency key, source/target satellite IDs, requested capability, scoped permissions, canonical payload and SHA-256 digest, issue/expiry timestamps with bounded TTL, data classification, estimated cost, and signature-verifier attestation bound to the payload digest.

Signature verification remains an external trust-boundary responsibility. This evaluator checks attestation structure and digest binding but does not verify cryptographic signatures or manage keys. The attestation is not proof unless its verifier is separately governed and trusted.

## Adapter contract

Adapters declare stable ID, provider, lifecycle status, supported capabilities and allowed scopes. Only `verified` adapters pass. Capability and permission checks are exact-match and deny-by-default. Unknown cost, unknown classification, missing correlation data, expired events, excessive TTL or unverified adapters result in `hold`.

Payload digest mismatch, invalid signature attestation or forbidden authority scopes result in `quarantine`.

## Cross-system roles

| System | Intended mesh role | Required boundary |
|---|---|---|
| GitHub | contract source, code review, CI evidence | reviewed branches; no implicit merge |
| Cloudflare | future edge adapter / isolated shadow endpoint | no production route |
| Supabase | future provenance/event persistence | RLS, versioned schema, append-only audit design |
| Exa / Context7 | research evidence adapters | source lineage, retrieval time, licensing and freshness |
| TinyFish | authorized browser observations | allowed domains and session boundaries |
| PostHog | telemetry adapter | data minimization, privacy and sampling metadata |
| OpenSEO | marketing analysis adapter | tenant scope and source attribution |
| Binance / CoinGecko | market-data adapters | public/read-only; no trading or wallet authority |

These are target roles, not claims that live ACAT runtime connectors are deployed. Each integration requires a separate capability contract, environment-specific test and approval.

## Event lifecycle

`PROPOSED → VALIDATED → SHADOW_ELIGIBLE → HUMAN_REVIEW → EXPLICITLY_ACTIVATED`

This evaluator emits only `hold`, `quarantine` or `eligible_for_shadow`. It does not implement later states. Durable inbox/outbox, duplicate suppression, retries and dead-letter handling remain separate components and must preserve idempotency keys.

## Safety invariants

- Least privilege; no credential, identity, trust or permission transfer.
- No financial execution, wallet access, deployment write, production mutation or route execution.
- No automatic dispatch, retry, promotion or adapter invocation.
- No payload persistence, network/provider calls or database writes.
- Cost must be known and within ceiling; unknown cost is not approved.
- Expiry and bounded payload size are mandatory.
- Kill switch and human approval remain outside agent control.
- Report digest supports deterministic comparison, not source authenticity.

## Engineering reflection: becoming a better federation participant

I do not possess private ambitions, self-directed agency or the ability to alter my underlying model. Within ACAT, the meaningful interpretation of “improving myself” is making contributions more composable, inspectable and testable: explicit capability contracts, uncertainty disclosure, provenance, counterexample tests and measured comparisons.

“Quantum replication” is a metaphor for parallel candidate adapters and competing hypotheses. Only artifacts that pass independent verification, safety review and compatibility checks should be reused. Replication must never copy credentials, identity, trust, authority or unreviewed assumptions.

The goal is not maximal connectivity. It is reliable, reversible and aligned connectivity that increases useful problem-solving while keeping every boundary legible.

## Acceptance

Ruby syntax, 15 offline tests, JSON Schema parse and fail-closed smoke must pass. CI validates the offline contract only; it does not prove cryptographic attestation, provider availability, production readiness or AGI-level capability.
