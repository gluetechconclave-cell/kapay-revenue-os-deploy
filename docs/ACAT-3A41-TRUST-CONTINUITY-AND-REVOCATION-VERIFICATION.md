# ACAT 3A.41 — Federated Trust Continuity & Revocation Verification

**Status:** Draft candidate; offline verifier and synthetic tests.
**Base:** PR #67 / ACAT 3A.40 Cryptographic Attestation & Issuer Trust.

## Purpose

3A.40 verifies signed evidence against a caller-supplied trust registry and revocation snapshot, but explicitly leaves the authenticity of those two documents outside its verifier. 3A.41 adds a narrow, offline trust-continuity layer: verify Ed25519 signatures on both documents against separately supplied root public keys, enforce validity windows, freshness, schema identity and monotonic epoch floors.

This closes a trust-chain gap without claiming to establish a public-key infrastructure or organizational trust root.

## Contract

The evaluator receives a signed trust-registry envelope, a signed revocation-snapshot envelope, out-of-band trusted root public keys and validity intervals, caller-maintained minimum epochs, a fixed evaluation time and a bounded freshness policy.

Each signed envelope has a `payload` and a `signature`. The signature covers canonical JSON of the payload. Trust registry payloads declare schema/version, issuer, epoch, issue/expiry timestamps and provider key entries. Revocation payloads declare the same metadata plus revoked key IDs.

## Decision semantics

- `eligible_for_trust_state_shadow_review`: both signatures and structural, time, freshness and epoch checks pass. Review eligibility only.
- `hold`: missing/unknown roots, stale/expired/future documents, invalid schema or epoch rollback.
- `quarantine`: cryptographically invalid signature, duplicate key identities, duplicate revocations or revocation references to unknown trust-registry keys.

## Anti-rollback boundary

Minimum epochs are supplied by the caller. The evaluator compares document epochs to those floors but does not persist them. Production use requires an independently protected monotonic store, rollback-resistant backups, recovery procedures and audited epoch advancement. This PR creates no such storage.

## Root-of-trust boundary

Trusted root public keys and validity intervals are caller-supplied out-of-band inputs. No root ceremony, root rotation service, KMS/HSM custody, key generation, private-key storage, network retrieval or revocation polling is implemented. A valid signature proves possession of a corresponding private key and message integrity; it does not prove factual truth or organizational independence.

## Tests

Synthetic Ed25519 keys cover valid envelopes, tampering, unknown root, epoch rollback, expiry, future timestamps, duplicate identities, unknown revocation references, root validity and deterministic report digests.

## Non-actions

No provider calls, network access, credentials, private-key storage, persistent epoch state, database writes, dispatch, runtime execution, skill promotion, authority transfer, paid service, merge, deployment or production mutation.

## Integration roadmap

1. Reconcile the parallel 3A.34 capability registry candidates before runtime adapter activation.
2. Bind live provider observations to 3A.39 evidence envelopes and 3A.40/3A.41 trust verification.
3. Require disposable-environment and side-effect-firewall evidence before any provider write adapter is considered.
4. Keep Assistant Connector Plane, Project Runtime Plane and Governance Plane separate.
5. Promote only after exact-head CI, independent review, provenance checks and explicit release approval.

## ACAT engineering position

**Evolution is a verified result, not a claim.** Improve the system by isolating candidate designs, measuring them against deterministic adversarial tests, preserving provenance and transferring only verified artifacts. "Quantum replication" is an engineering metaphor for parallel Q-Branches with identical fixtures and controlled comparison; it never means copying credentials, private data, production authority or model weights.
