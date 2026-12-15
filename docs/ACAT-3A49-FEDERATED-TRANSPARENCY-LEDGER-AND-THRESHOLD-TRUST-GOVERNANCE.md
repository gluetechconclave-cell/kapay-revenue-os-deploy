# ACAT 3A.49 — Federated Transparency Ledger & Threshold Trust Governance

**Status:** Draft, offline evidence evaluator; no trust mutation or production integration.  
**Parent:** 3A.48 — Independent Trust Roots & Recovery Barrier Attestation.

## Objective

Make trust governance auditable across satellites without allowing one satellite, model or provider to silently rewrite trust history. 3A.49 introduces a reviewable append-only evidence ledger, externally pinned checkpoints, and threshold approvals by distinct governance custodians and transparency witnesses.

## Evidence model

- Governance proposal: allowlisted action (ROOT_ADD, ROOT_ROTATE, ROOT_REVOKE, POLICY_CHANGE), target, rationale and proposal ID.
- Custodian approvals: Ed25519 signatures over canonical proposal evidence. The evaluator requires a configured signature threshold and distinct administrative domains.
- Append-only ledger: contiguous sequence, previous-record digest, per-entry digest and deterministic Merkle root.
- Transparency checkpoint: tree size and Merkle root, signed by independently registered witnesses. Witness threshold and distinct administrative domains are required.
- External anti-fork anchor: expected checkpoint digest and minimum checkpoint sequence are supplied independently.
- Registry pins: custodian and witness registry digests and monotonic sequence floors are externally supplied.

## Decisions

- transparency_checkpoint_attested_for_review: evidence passes; human review only.
- hold: quorum, independent floor or evidence is incomplete.
- quarantine: invalid signatures, digest mismatch, ledger fork, sequence rollback or unallowlisted action.

A verified proposal is not executed. The evaluator does not select a winning policy or trust root.

## Federation interaction

The ledger is a common evidence format for Cognitive, Research, Memory, Evolution, Alignment and Verification satellites. External services may contribute signed evidence through capability-scoped adapters. Each adapter declares provenance, data classification, scopes, idempotency, timeout, budget and failure semantics. A service response is evidence, not authority.

Q-Branch alternatives:
- A: independently pinned offline ledger checkpoints (implemented as an evaluator).
- B: externally witnessed transparency log with gossip/fork detection (future).
- C: threshold/M-of-N custodians with organizational separation and recovery ceremonies (partially represented in evidence; operational governance future).

## Safety boundary

No root addition/rotation/revocation, policy change, registry mutation, trust promotion, revocation execution, key ceremony, provider calls, credential access, database writes, runtime restart, deployment or production mutation. All authority flags are false. Human approval remains mandatory.

## Limitations and next gate

The evaluator validates supplied evidence but does not operate a distributed log, publish checkpoints, establish real organizational independence, protect external pins, or provide a production key ceremony. Merkle hashing is deterministic integrity evidence, not proof of availability or global consistency. Registry authenticity still depends on out-of-band pins. A later stage must specify gossip, split-view detection, key lifecycle, signer-independence audits and durable external checkpoint storage before any live trust use.
