# ACAT 3A.48 — Independent Trust Roots & Recovery Barrier Attestation

**Status:** Draft implementation; offline evaluator and adversarial CI only.  
**Parent:** 3A.47 Federated Recovery Checkpoints & Rollback Proof.

## Purpose

Close two trust gaps: a checkpoint cannot authenticate its own anti-rollback floor, and a federation barrier must not be accepted merely because a participant declares it.

## Three evidence layers

1. **Root registry:** Ed25519 public keys with issuer identity and explicit roles (anchor issuer or barrier coordinator). Its canonical SHA-256 digest and minimum sequence are supplied out-of-band; the registry cannot authenticate its own pin.
2. **Anchor registry:** signed per-satellite high-water records bind generation, journal sequence, checkpoint digest, journal-head digest, issuer/domain and observation time. Registry digest and sequence floor are independently pinned.
3. **Barrier coordinator attestation:** a coordinator signature binds recovery ID, barrier epoch, exact satellite set and each anchor commitment.

The evaluator detects pin mismatch, registry rollback, anchor tampering, duplicate/missing/unexpected satellites, issuer-domain quorum failures, stale/future revocation evidence, coordinator forgery, barrier forks and commitment mismatch.

## Trust assumptions

- Root and anchor registry pins and sequence floors must come from an independently protected channel/store, never from the registries themselves.
- Issuer domains represent distinct administrative/security domains. Their independence is a governance assertion requiring audit; different key IDs alone do not prove organizational independence.
- Coordinator signatures authenticate a declared barrier, not atomicity of a distributed snapshot. A trusted prepare/commit protocol remains future work.
- Root authenticity still depends on out-of-band pin distribution. No HSM/KMS, transparency log, online revocation service or key ceremony is implemented here.
- Signatures prove key possession and payload integrity, not truth of satellite state.

## Decisions

- barrier_attested_for_review: evidence checks passed; human review only.
- hold: evidence is incomplete, stale or not independently established.
- quarantine: signature, pin, rollback, identity, fork or integrity violation.

No majority vote, automatic trust promotion or coordinator election occurs.

## Q-Branch alternatives

- A — offline pinned registries: minimal complexity; manual pin distribution and rotation.
- B — transparency-backed registries: externally witnessed append-only roots; stronger fork detection, more service dependencies.
- C — threshold governance: multiple independent custodians approve root changes; stronger separation, higher coordination cost.

Current implementation is A. B/C remain review candidates, not automatic upgrades.

## Safety boundary

Review-only. No key rotation, registry update, revocation, checkpoint ingestion, restore/rollback, event replay, runtime restart, provider calls, credential reads, database writes, policy/permission changes, deployment or production mutation. All authority flags are false; human approval is required.

## Verification and next gate

The dedicated workflow runs Ruby syntax checks, ephemeral Ed25519 adversarial tests, JSON Schema parsing and fixture validation. Test keys are generated in memory and never persisted.

Before live use, ACAT needs independently stored pins, a documented key ceremony and rotation/revocation process, audited issuer-domain ownership, coordinator failover semantics and a tested atomic barrier protocol. These are separate security-reviewed stages requiring explicit approval.
