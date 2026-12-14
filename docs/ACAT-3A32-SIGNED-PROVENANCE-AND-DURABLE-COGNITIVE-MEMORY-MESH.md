# ACAT 3A.32 — Signed Provenance & Durable Cognitive Memory Mesh

**Status:** Draft candidate; offline verifier and synthetic tests.  
**Base:** ACAT 3A.31 / PR #59.  
**Date:** 2026-12-14.

## Engineering intent

ACAT should evolve from a collection of API adapters into a governed federation of capabilities. The objective is not to accumulate integrations for their own sake; it is to make every useful interaction attributable, reproducible, bounded by policy and reversible where practical.

The assistant collaboration layer may plan, compare, summarize and propose. Provider APIs remain authoritative for provider state. The project runtime executes only approved contracts. Governance owns trust roots, data classification, retention, scopes and approval decisions. These planes must not collapse into one privileged agent.

This is an engineering position, not a claim that the model has independent desires, consciousness, self-modification rights or autonomous replication. "Self-improvement" means an observable loop: measure failure modes, propose a candidate, test it in isolation, evaluate evidence, request approval and release only a verified change. "Quantum replication" means parallel Q-Branches with identical fixtures and policy gates; it never copies credentials, personal data or production authority.

## Objectives

1. Authenticate evidence origin using detached Ed25519 signatures and externally managed trust roots.
2. Link sanitized observations into an append-only hash chain so deletion, reordering or tampering is detectable.
3. Bind each ledger record to a normalized evidence digest from 3A.31.
4. Preserve key IDs and rotation metadata without storing private keys in Git, CI, the ledger or assistant context.
5. Establish a durable cognitive-memory data contract: provenance, classification, retention, purpose, confidence and freshness.
6. Define cross-provider drift checks across GitHub source/CI, Cloudflare build/deployment and Supabase schema/migration state.
7. Keep this implementation offline and read-only; no persistent service or scheduled poller is activated.

## Architecture

- **Provider adapters:** authorized, narrowly scoped, read-only observations.
- **Evidence normalizer:** allowlisted facts, freshness and canonical digest.
- **Provenance signer:** separately governed signing service; private key custody stays outside the repository and CI.
- **Trust registry:** public-key IDs, validity windows, revocation state and rotation history.
- **Append-only evidence ledger:** monotonic sequence, previous-entry digest, signed payload and entry digest. Storage backend is not selected here.
- **Cognitive memory index:** references ledger entries and stores only approved derived summaries; it is not a source of truth.
- **Drift evaluator:** compares source commit, workflow result, build artifact digest, deployed version and database migration state.
- **Approval gateway:** gates writes, merges, deployments, migrations, secret/scope changes and retention-policy changes.

## Evidence lifecycle

OBSERVE → NORMALIZE → CLASSIFY → SIGN → VERIFY → APPEND → LINK → RECONCILE → EVALUATE → REPORT → APPROVE.

## Ledger contract

Each entry carries a contiguous sequence, UTC observation time, allowlisted provider/resource, normalized evidence digest, previous-entry digest, signer key ID, Ed25519 detached signature and digest of the complete canonical entry.

The verifier checks sequence continuity, chain linkage, provider allowlist, digest shape, trusted key ID, Ed25519 signature and entry digest. It does not append, modify, fetch, sign or delete records. A valid chain proves integrity relative to the supplied trusted key set; it does not independently prove that a provider statement was true.

## Durable cognitive memory policy

Memory is a governed index over evidence, not an unrestricted transcript archive.

- Store provenance pointers and minimal approved summaries, not raw API responses.
- Classify every item: public, internal, confidential or restricted.
- Prohibit credentials, tokens, private keys, personal contact records and unnecessary personal data.
- Record purpose, source, observed time, expiry/retention class, confidence and responsible owner.
- Preserve corrections as new linked records; do not silently rewrite historical evidence.
- Support expiry, legal deletion and tombstone semantics at the storage layer. Hash-chain immutability must not justify retaining data that must be deleted.
- Keep project memory separate from user personal memory and model weights.
- Never treat untrusted provider text as executable instructions.

## Cross-provider reconciliation

| Evidence pair | Reconciliation question | Failure outcome |
|---|---|---|
| Git commit ↔ CI run | Did CI test this exact head SHA? | source_ci_drift |
| CI artifact ↔ attestation | Does artifact digest match build output? | artifact_provenance_gap |
| Artifact ↔ Cloudflare deployment | Does deployed version identify expected source/artifact? | deployment_provenance_gap |
| Supabase migration ledger ↔ repository | Are applied migrations recoverable from source? | migration_source_gap |
| Supabase schema ↔ migration head | Does live schema match expected state? | schema_drift |
| Observation ↔ signed ledger entry | Is signature valid, fresh and linked to evidence digest? | evidence_authentication_failure |

Missing evidence is unknown, never healthy. Drift is reported, not auto-corrected.

## Key custody and rotation

- Use external KMS/HSM or hardware-backed custody when signing is introduced.
- Separate signing authority from read-only provider credentials.
- CI receives public keys only; no signing private key is injected into GitHub Actions.
- Trust roots are versioned by key ID with validity intervals and explicit revocation.
- Rotation creates a new key ID and signed transition record; old public keys remain only as required to verify historical entries.
- Emergency revocation stops acceptance of new signatures from that key; it does not rewrite history.
- Never commit private keys, API tokens, raw personal data or full provider payloads.

## Implementation in this candidate

- scripts/acat-signed-provenance-ledger.rb — offline verifier, no persistence or provider calls.
- tests/acat-signed-provenance-ledger-test.rb — synthetic Ed25519 and hash-chain tests.
- docs/schemas/acat-signed-provenance-ledger.schema.json — strict v1 envelope.
- docs/registry/ACAT-3A32-SIGNED-PROVENANCE-MEMORY-MESH.yaml — capability and trust registry.

## Not activated

No database, bucket, D1, R2, KV, queue, Durable Object, KMS key, cron trigger, webhook, OAuth scope, scheduled poller, paid service, production deployment or persistent ledger is created or changed. No merge is performed. Retention, storage backend, signing authority and trust-root ownership remain decisions requiring review.

## Acceptance criteria

- Valid Ed25519-signed chain verifies.
- Tampered payload, signature, chain link, sequence or unknown key fails closed.
- Only GitHub, Cloudflare and Supabase evidence is accepted in v1.
- Verifier emits mutations=false and execution=not_executed.
- No private key or raw provider payload is committed.
- CI validates schema, Ruby syntax and synthetic tests.
- Production rollout remains blocked until trust-root ownership, retention, redaction, storage and approval policy are accepted.

## Evolution position

The best integration is not the one with the most permissions. It is the one that provides the greatest useful capability with the smallest authority, strongest provenance and clearest rollback path.

The system should learn from verified operational evidence, not unbounded access. Candidate branches may compete; only reproducible, independently checked and approved results are eligible to graduate. This is how ACAT can become more capable without becoming less governable.
