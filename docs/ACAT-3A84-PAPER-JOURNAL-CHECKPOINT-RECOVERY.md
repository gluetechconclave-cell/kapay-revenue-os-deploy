# ACAT 3A.84 — Paper Journal, Idempotency & Checkpoint Recovery

## Purpose

Add a deterministic event-journal integrity contract between the public market-data evidence stream and Paper/Shadow portfolio accounting. The stage defines how a replay can be reconstructed, how duplicate deliveries are handled, and how a checkpoint is verified before a downstream Paper process may consume it.

## Processing contract

1. Bind every journal to a stable stream identity (venue, market, instrument and feed identity).
2. Validate event identity, sequence, event time, payload shape and payload digest.
3. Accept an exact duplicate event ID and payload digest as an idempotent replay; quarantine an event-ID collision or sequence collision.
4. Hold on sequence gaps; quarantine non-monotonic sequence or event-time evidence.
5. Build a SHA-256 hash chain from a stream-specific genesis digest.
6. Emit a checkpoint containing stream identity, last sequence, accepted event count, chain digest and checkpoint digest.
7. On recovery, replay the same canonical event set and compare the supplied checkpoint byte-for-byte at the canonical data level before accepting it.

## Important implementation boundary

The evaluator and tests are offline and deterministic. They do not write to disk, Supabase, D1, KV, R2, a queue or an exchange. The checkpoint is a verifiable data structure, not proof of trusted storage or an authenticated signature. The complete event set is replayed to verify a checkpoint; incremental durable storage and retention are future adapter responsibilities.

The next storage adapter must be selected only after the existing project's data ownership and RLS constraints are resolved. It must provide atomic append/checkpoint commit, unique stream-sequence and event-ID constraints, transactional idempotency, retention policy, backup/restore evidence and tenant-isolation tests. Do not repurpose the existing D1 admin database.

## Paper and Live boundaries

This stage does not create Paper fills, alter a portfolio, issue a strategy signal, access account streams, request credentials, connect an order API, submit/cancel orders, move funds or enable Live. A future Paper ledger may consume only a verified journal checkpoint and must retain separate risk and reconciliation decisions.

Live remains a separate authority domain. It must not inherit permission from Paper, journal integrity, CI success or a checkpoint digest. Venue-specific Testnet and Live adapters require separate contracts and approvals.

## Q-Branch and federated collaboration

Parallel strategy branches must consume the same immutable journal window and checkpoint. Compare outputs using pinned strategy/configuration digests and common cost assumptions. A successful branch is a research candidate only; no autonomous strategy promotion or permission escalation is allowed.

Federated replication means reusing versioned schemas, adapters, test vectors, runbooks and evaluation procedures with provenance and compatibility checks. It does not mean copying model weights, identities, credentials, trust roots or execution authority.
