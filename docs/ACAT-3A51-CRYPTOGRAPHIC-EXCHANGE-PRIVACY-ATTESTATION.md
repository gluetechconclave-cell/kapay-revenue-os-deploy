# ACAT 3A.51 — Cryptographic Exchange Attestation & Privacy Gate

**Status:** Draft; offline cryptographic verifier and privacy contract.  
**Parent:** 3A.50 Federated Cognitive Interoperability Protocol.

## Objective

Authenticate the 3A.50 exchange envelope with Ed25519, independently pin trust and revocation snapshots, detect replay against a supplied monotonic snapshot, and enforce data minimization before an exchange can be considered for human review.

## Reuse, not duplication

Composes 3A.40 issuer-bound Ed25519 verification, 3A.46 event-journal provenance, 3A.48 independent trust roots, 3A.49 threshold governance and 3A.50 exchange contracts. Creates no new key store, trust registry, replay database, evidence store, queue or runtime.

## Signed envelope

The Ed25519 signature covers canonical JSON of the complete envelope. Verification binds key ID, issuer, provider identity, algorithm, key validity interval, trust registry digest and revocation snapshot digest. SHA-256 pins must arrive independently of the registry being evaluated.

## Replay and idempotency

The evaluator requires a replay-guard snapshot, monotonic sequence, external digest pin and minimum sequence floor. A previously observed idempotency key is quarantined. This detects replay but does not atomically consume a nonce or append to durable storage. A future live adapter must use a transactional compare-and-set or unique constraint at the system of record.

## Privacy and data minimization

An allowlisted envelope field set rejects credential/secret and raw personal-data fields. Raw evidence payloads are prohibited. A minimization manifest, maximum canonical size, classification allowlist and bounded envelope TTL are mandatory. Only references/digests and minimum routing metadata should cross satellite boundaries. Retention metadata is not a deletion guarantee; the owning data system must enforce and audit retention/deletion.

## Decisions

- cryptographic_exchange_attested_for_privacy_review: signature, pinned snapshots, replay floor and privacy checks pass; human review only.
- hold: incomplete or non-current temporal metadata.
- quarantine: invalid signature, pin mismatch, replay, identity mismatch, policy violation or sensitive/raw payload detected.

## Bounded self-improvement doctrine

The ACAT cognitive co-architect may propose and compare improvements to prompts, decomposition, schemas, adapters, tests, Q-Branch experiments, observability and documentation. Q-Branches are parallel hypothesis experiments under identical constraints, not literal model copies or autonomous self-replication. Only reviewed, reproducible artifacts may transfer. Model weights, identity, keys, trust, permissions, budgets and execution authority are never self-modified or transferred by this process.

A proposal is not a verified artifact; a verified artifact is not a reviewed artifact; a reviewed artifact is not an approved deployment. Every change is logged, benchmarked, reversible and independently reviewed. No background work is implied.

## Explicit non-actions

No provider calls, network access, credential use, task execution, event dispatch, memory/database writes, durable nonce consumption, production key ceremony, trust/permission mutation, model update, merge, deployment, paid service or production mutation.

## Limitations and promotion gates

A valid signature proves key possession and envelope integrity, not claim truth, provider competence or organizational independence. Registry authenticity depends on independent pins. The replay guard is a supplied snapshot and is not concurrency-safe. Privacy checks are contract checks, not legal compliance certification or proof of downstream deletion. Before live adapters: authenticated pin distribution, atomic idempotency at the system of record, provider-side scope enforcement, privacy/retention controls, key lifecycle/rotation, independent kill switch, telemetry redaction, negative integration tests and rollback proof.
