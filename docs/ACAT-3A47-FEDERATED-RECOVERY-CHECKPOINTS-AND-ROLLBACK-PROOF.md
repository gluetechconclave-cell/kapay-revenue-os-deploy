# ACAT 3A.47 — Federated Recovery Checkpoints & Rollback Proof

**Status:** Draft; offline evaluator and adversarial test contract.  
**Base:** 3A.46 Federated Trust Attestation & Immutable Event Journal.

## Mission
Extend the trust/event chain with verifiable recovery checkpoints. Recovery must preserve evidence continuity, policy and capability identity, and must never silently increase authority. A successful evaluation is permission to submit a recovery proposal for human review, not permission to restore or execute it.

## Checkpoint envelope
A checkpoint binds satellite identity, recovery ID, federation barrier epoch, monotonic generation, journal sequence/head digest, state digest, policy digest, capability-contract digest, creation time, issuer/provider/key identity, minimized authority snapshot and Ed25519 signature. The checkpoint digest is SHA-256 over the canonical signed envelope. The signature covers canonical checkpoint content excluding signature and checkpoint digest.

## Anti-rollback
Each satellite requires an independently trusted high-water anchor containing minimum checkpoint generation and journal sequence. A checkpoint below either floor is quarantined. At the floor, a mismatching pinned checkpoint or journal digest is a fork. Missing anchors hold evaluation. Anchors must be distributed and protected outside the checkpoint bundle; a checkpoint cannot authenticate its own anti-rollback floor.

## Cross-satellite consistency
A recovery manifest pins recovery ID, barrier epoch, exact required satellite set and expected checkpoint digest per member. Missing members hold; duplicate or unexpected members, manifest digest mismatch and barrier disagreement quarantine. Matching timestamps alone do not prove atomic distributed snapshots; the barrier epoch and manifest require a separately trusted coordinator.

## Policy, capabilities and authority
Per-satellite policy and capability-contract digests are compared with externally supplied expected digests. Drift holds review. Restored allowed capabilities must be a subset of an independently supplied authority ceiling; required deny constraints cannot be removed. Production writes, credential access, permission changes, external dispatch and autonomous execution must remain explicitly false. This is a structural contract check, not a live authorization simulation.

## Q-Branch and service federation
Q-Branches can compare recovery strategies against identical pinned checkpoints and constraints, measuring recovery completeness, reproducibility, time, cost and regressions. GitHub holds versioned contracts and CI evidence. Cloudflare is a presentation/runtime boundary, not an implicit authority source. Supabase remains the existing structured state system; this stage creates no tables or writes. External research, telemetry and analytics adapters may contribute source-attributed evidence, but cannot supply their own trust root or approve recovery.

## Decisions
- recovery_coherent_for_review: all supplied structural, signature, anti-rollback, policy, capability and authority checks pass.
- hold: incomplete evidence, missing anchors, stale revocation data or expected policy/capability drift.
- quarantine: signature/digest tampering, rollback below trusted floors, manifest fork, cross-satellite barrier conflict, revoked issuer or authority expansion.

## Safety and limitations
Offline evaluator only. No checkpoint creation/ingestion, event replay, restore, rollback, promotion, runtime restart, provider calls, credentials, database writes, policy/permission changes, model updates, deployment, paid actions or production mutation. Human approval remains mandatory. A signed checkpoint proves key possession and integrity, not state truth. A high-water anchor is only as trustworthy as its independent distribution and storage. This evaluator does not prove that a recovery image is safe to execute, that all satellites were represented, or that a distributed snapshot was truly atomic.

## Verification
Dedicated CI performs Ruby syntax validation, deterministic offline adversarial tests, schema parsing and fixture structure checks. Synthetic cases cover valid multi-satellite checkpoints, tampering, rollback, journal rollback, missing members, barrier conflicts, policy/capability drift, authority expansion, weakened deny constraints, revoked keys, unpinned trust registry, manifest mismatch and invalid signatures.


## Cognitive co-architect doctrine
The project-wide role, external satellite model, bounded self-improvement loop, Q-Branch replication metaphor, evidence rules and human approval boundaries are defined in docs/ACAT-COGNITIVE-COARCHITECT-AND-FEDERATED-SELF-IMPROVEMENT.md. This stage records the doctrine; it does not assert that every external service is connected or that autonomous production execution exists.
