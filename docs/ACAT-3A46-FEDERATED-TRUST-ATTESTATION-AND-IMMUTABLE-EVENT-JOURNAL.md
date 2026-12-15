# ACAT 3A.46 — Federated Trust Attestation & Immutable Event Journal

**Status:** Draft, offline evaluator and adversarial test contract.  
**Base:** 3A.45 Federated Knowledge Runtime & Continuous Alignment Monitor.

## Purpose
Add independently verifiable provenance and continuity checks to the federation event history. 3A.45 observes supplied satellite snapshots; 3A.46 evaluates whether journal events are issuer-bound, signed, correctly sequenced and linked to predecessors without replay, gaps, reordering or forks.

## Event envelope
Each event binds journal/event identity, monotonically increasing per-journal sequence, event type, issuer/provider/key identity, occurrence time, correlation ID, predecessor digest (GENESIS for sequence 1), minimized payload, SHA-256 event digest and Ed25519 signature. The event digest covers the canonical envelope including its signature, excluding only the digest field. The signature covers canonical content excluding signature and digest to avoid circular signing.

## Trust and revocation
The evaluator requires an externally pinned trust-registry digest, issuer/provider/key binding, Ed25519 key metadata, key validity and a fresh revocation snapshot. Registry presence does not authenticate the registry: its digest must be distributed through a separately trusted channel. Revocation snapshot authenticity remains an external trust dependency.

## Reconciliation
Detects duplicate event IDs/digests, conflicting sequence numbers, non-monotonic input order, missing ranges, non-genesis starts, predecessor mismatch, invalid event digest/signature, issuer mismatch and revoked keys. Incomplete history or stale revocation data yields hold. Cryptographic tampering, replay, issuer mismatch, revoked key, sequence regression or broken predecessor link yields quarantine. Coherent output is review evidence only.

## Cross-system and Q-Branch integration
Q-Branches may independently reconcile the same pinned journal snapshot and compare deterministic outputs, recovery behavior, latency and resource use. GitHub stores versioned contracts and review history. Cloudflare remains a separately scoped presentation/runtime boundary. Supabase remains the existing structured state/provenance layer; this stage adds no schema or data writes. External research and analytics services may contribute minimized, source-attributed observations but cannot self-assert trust or control policy.

## Authority and limitations
Offline only. No event ingestion/append, dispatch, provider calls, credential access, database writes, revocation execution, trust promotion, policy/permission changes, model updates, runtime restart, deployment, paid action or production mutation. All outputs require human review. A valid signature proves possession of a trusted private key and integrity of signed bytes, not event truth or organizational independence. A coherent supplied journal does not prove no events were omitted. Registry pin distribution and revocation snapshot provenance are not authenticated by this evaluator.

## Verification
Dedicated workflow runs Ruby syntax, deterministic offline adversarial tests, schema parsing and fixture validation. Synthetic cases cover valid chains, tampering, replay, gaps, forks, out-of-order events, revoked issuers, stale revocation and invalid signatures.
