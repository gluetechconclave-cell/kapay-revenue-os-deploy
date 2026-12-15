# ACAT 3A.40 — Cryptographic Attestation & Issuer Trust

**Status:** Draft; offline cryptographic verifier and synthetic tests.  
**Base:** 3A.39 Federated Provider Attestation & Cross-System Evidence Protocol.

## Purpose

3A.39 standardized evidence envelopes but treated signature verification as an externally asserted boolean. 3A.40 replaces that assertion with actual Ed25519 verification over a deterministic canonical representation of each evidence envelope.

This moves ACAT from "a provider says this evidence is verified" to "the verifier checks a signature against a separately pinned issuer key".

## Trust model

The verifier accepts three distinct inputs:
1. **Trust registry:** key ID, provider, issuer, algorithm, public key, validity interval and registry expiry.
2. **Pinned registry digest:** expected SHA-256 supplied independently of the registry document. A mismatch quarantines the evaluation.
3. **Revocation snapshot:** observation/expiry timestamps and revoked key IDs. Missing, stale or expired snapshots fail closed.

The trust registry's authenticity still depends on secure out-of-band distribution of its pinned digest. This evaluator does not implement a root CA, registry-signing ceremony, HSM, KMS or online revocation fetch.

## Signed evidence

Each envelope binds:
- evidence ID, provider, issuer and correlation ID;
- observation and expiry timestamps;
- payload and payload digest;
- Ed25519 key ID and Base64 signature.

The signature covers canonical JSON of the full envelope excluding only the signature field itself. The payload digest independently binds canonical payload content. Provider and issuer are checked against the trusted key entry.

## Decision semantics

- `eligible_for_cryptographic_shadow_review`: signatures and structural/time/trust checks pass; review only.
- `hold`: unknown key, unsupported algorithm, stale registry/revocation state, insufficient quorum or incomplete evidence.
- `quarantine`: signature/payload tampering, revoked key, trust-registry pin mismatch, issuer/provider binding mismatch or duplicate evidence identity.

The default quorum requires two distinct provider identities. Distinct keys or provider labels do not prove organizational independence.

## Key lifecycle

The trust entry contains `valid_from` and `valid_until`; rotation is represented by adding a new key ID while retaining the old key for historical verification during its allowed interval. Revocation is represented in the separately refreshed revocation snapshot. Emergency revocation should quarantine affected evidence and trigger re-evaluation of dependent decisions. Never silently rewrite old attestations.

## Security and implementation limits

- Uses Ruby OpenSSL Ed25519 support; no new gem or paid service.
- Canonicalization is deterministic for JSON-compatible values; schema validation is required at the boundary.
- Revocation snapshot authenticity is not cryptographically verified here.
- The pinned digest is a trust bootstrap input, not proof of who supplied it.
- A valid signature proves key possession and message integrity, not factual truth, safe intent or independent corroboration.
- The offline evaluator does not fetch providers, retrieve payloads, persist nonces, dispatch events or create a runtime.
- Passing only grants eligibility for isolated shadow review; it does not grant execution or promotion authority.

## Tests and CI

The adversarial suite creates ephemeral Ed25519 keys and checks valid signatures, altered signatures, payload tampering, registry pin mismatch, revoked keys, issuer/provider mismatch, stale/expired trust state, unsupported algorithms, unknown keys, expiry, future evidence, duplicate IDs and insufficient quorum.

## Non-actions

No provider API calls, credentials, network access, database writes, key storage, KMS/HSM integration, event dispatch, runtime execution, skill promotion, authority transfer, Cloudflare changes, deployment, paid services or production mutations.

## Next hardening steps

1. Define a signed trust-registry distribution and root-key ceremony.
2. Authenticate revocation snapshots and support monotonic revocation epochs.
3. Add key-rotation overlap and historical signature verification policy.
4. Add schema validation for input envelopes and algorithm agility policy.
5. Add isolated provider adapters only after 3A.38 disposable-environment proof and Pages/Workers topology resolution.
