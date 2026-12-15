# ACAT 3A.44 — Verified Knowledge Integration Gate

**Status:** Draft offline evaluator; synthetic integration bundle only.  
**Base:** 3A.43 Adaptive Q-Branch Evolution Lab.

## Purpose

3A.44 composes the existing cryptographic attestation, semantic evidence graph, cross-satellite benchmark and Q-Branch comparison reports into one fail-closed knowledge-review gate. It does not replace those evaluators and does not create a second evidence store.

## Integration contract

The input bundle pins the report digest of each upstream report. The gate recomputes deterministic SHA-256 report digests, checks schema identity and expected pins, and requires each upstream decision to be eligible for its intended review stage. It additionally requires complete cryptographic verification and a provider quorum, no unresolved semantic contradictions, a benchmark sample above the configured minimum, a complete Q-Branch comparison, and a distinct independent-review quorum with a record digest.

A digest pin establishes content consistency relative to the supplied pin; it does not establish who supplied the pin or authenticate the reviewer. Signature verification of evidence remains the responsibility of 3A.40. The review record's authenticity and reviewer independence remain external trust inputs and must be verified by a future authorized identity/review service.

## Outcomes

- `eligible_for_human_knowledge_review`: all declared checks pass; only a human review packet is prepared.
- `hold`: evidence is incomplete, below configured sample thresholds, or has unresolved contradictions.
- `quarantine`: malformed/tampered report, digest-pin mismatch, schema mismatch, or upstream quarantine.

The report lists candidate artifact digests from the Q-Branch comparison. It does not copy, publish, promote or transfer those artifacts.

## Federation

GitHub remains the source of versioned contracts and CI evidence. Cloudflare Pages may publish previews; Workers remains separately scoped pending topology resolution. Supabase remains the existing governed state/provenance system; this stage adds no migration or duplicate store. Exa, Context7 and TinyFish can contribute source-attributed research; PostHog minimized aggregate telemetry; OpenSEO attributed market signals; CoinGecko and Binance read-only public market observations. These are intended capability roles, not claims of live production connectivity.

## Authority boundary

No network/provider calls, credentials, database writes, dispatch, model updates, trust changes, permission changes, skill promotion, artifact transfer, production mutation, paid action or deployment. A passing report grants no runtime authority. Human approval and a separate authorized promotion workflow remain mandatory.

## Limitations and next evolution

This is a composition gate, not an independent re-verification of upstream raw evidence. Report digests do not replace signed provenance. Distinct reviewer IDs do not prove human independence. Benchmark minimums are policy parameters and do not prove representativeness. Future work should bind review attestations to a verified identity issuer, preserve revocation/freshness evidence, and require reproducible compatibility and rollback checks before any approved knowledge package is promoted.
