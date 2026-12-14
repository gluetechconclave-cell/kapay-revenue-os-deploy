# ACAT 3A.39 — Federated Provider Attestation & Cross-System Evidence Protocol

**Status:** Draft / offline evaluator and protocol contract.  
**Base:** 3A.38 Runtime Attestation & Disposable Environment Gate.  
**Branch:** `feature/acat-3a39-provider-attestation-evidence-protocol`

## Executive intent

Move ACAT from a collection of individually described integrations toward a federated evidence fabric. Each satellite may observe a different part of reality, but all observations must be traceable, time-bounded, correlated, classified and independently reviewable before they influence a shared decision.

This stage standardizes the evidence boundary. It does not turn connected services into trusted agents, and it does not grant them authority over one another.

## Federated topology

- **ACAT CORE:** policy, mission alignment, orchestration and decision governance.
- **Evidence plane:** normalized provider envelopes with source, issuer, timestamp, expiry, classification, digest and correlation identity.
- **Satellite adapters:** GitHub, Cloudflare Pages/Workers, Supabase, Exa, Context7, TinyFish, PostHog, OpenSEO and read-only market-data sources. Registry presence is not proof of live connectivity.
- **Verification plane:** schema validation, provenance/freshness checks, contradiction detection, independent review and deterministic report digests.
- **Q-Branch laboratory:** parallel candidate adapters and competing interpretations, isolated from shared authority.
- **Evolution plane:** versioned artifacts, baseline comparisons, regression tests, review and controlled promotion.

## Canonical evidence envelope

Every provider observation should eventually map to:
- immutable `evidence_id` and provider identity;
- issuer and source/resource reference;
- common `correlation_id` and source revision;
- observation time and expiry;
- data classification and minimization declaration;
- payload digest and externally verifiable signature/attestation;
- structured claims with explicit semantics;
- retrieval method, adapter version and evidence lineage.

Raw secrets, access tokens, credentials, unnecessary personal data and unrestricted payload dumps are prohibited. Prefer references and digests over copying sensitive payloads into the federation.

## Evaluation protocol

The 3A.39 offline evaluator checks:
1. correlation identity;
2. unique evidence IDs;
3. allowlisted provider identities;
4. source and issuer presence;
5. timestamp validity, freshness and expiry;
6. payload digest format;
7. externally supplied signature-verification assertion;
8. minimum distinct-provider quorum;
9. contradictions in claims with the same key.

Outcomes:
- `eligible_for_cross_system_shadow_review`: all structural gates pass; review only.
- `hold`: incomplete, stale, unverified or insufficient evidence.
- `quarantine`: duplicate identity or contradictory cross-provider claims.

Distinct provider IDs are only a conservative independence proxy. They do not prove independent ownership, infrastructure, signing keys or data lineage. A future live verifier must validate cryptographic signatures and issuer trust out-of-band.

## Cross-system collaboration contracts

| Satellite | Evidence contribution | Boundary |
|---|---|---|
| GitHub | source revision, PR, workflow/check evidence | no merge or repo policy changes |
| Cloudflare Pages | preview/build/deployment evidence | no configuration or deployment mutation |
| Cloudflare Workers | build/runtime metadata when properly scoped | no execution or production mutation |
| Supabase | migration, schema, RLS and audit evidence | read-only until separately approved |
| Exa / Context7 | research and documentation provenance | cite source, freshness and license constraints |
| TinyFish | authorized browser observations | no credential or transaction action without approval |
| PostHog | privacy-minimized telemetry evidence | no raw personal event export |
| OpenSEO | keyword, search and AI-visibility evidence | tenant scope and source attribution |
| Binance / CoinGecko | public market observations | no trading, wallet, custody or fund movement |

These are target contracts, not claims that all adapters are deployed in the ACAT runtime.

## Q-Branch / “quantum replication”

Q-Branches are parallel experimental workspaces:
1. fork a versioned adapter or skill artifact;
2. run identical synthetic fixtures and adversarial tests;
3. compare accuracy, calibration, latency, cost and regression against a baseline;
4. record lineage and independent review;
5. transfer only the verified artifact, test suite and provenance package.

No transfer of model identity, credentials, permissions, trust scores, budget, user data or execution authority. This is not literal model self-copying or modification of the underlying GPT model weights.

## Controlled self-improvement doctrine

ACAT may propose improvements to prompts, schemas, routing rules, evaluators, documentation, adapters and test suites. Every proposal must have a baseline, hypothesis, measurable acceptance criteria, adversarial tests, rollback reference and human review. Security policies, permission boundaries, production code and live integrations require explicit approval.

Cycle: `Observe → Hypothesize → Specify → Prototype → Test → Shadow → Review → Promote → Measure`.

A passing static report never grants runtime permission. No agent may authorize itself, attest its own independence, or silently widen its own capability scope.

## Metrics

Establish baselines before setting targets:
- evidence completeness and freshness;
- contradiction detection precision / recall against labelled fixtures;
- issuer-verification coverage;
- independent-review agreement and calibration;
- stale-evidence rejection rate;
- false quarantine / missed contradiction rate;
- adapter availability, P95 latency and cost per evidence item;
- regression rate and rollback success.

Unknown measurements remain unknown; do not convert missing telemetry into healthy status.

## Implementation in this PR

- Ruby offline evaluator and deterministic report digest;
- strict JSON Schema and synthetic fixture;
- 17 adversarial tests;
- workflow validation;
- Integration Registry and Evolution Core documentation updates.

## Explicit non-actions

No provider API calls, credentials, database writes, queue writes, event dispatch, runtime execution, skill promotion, authority transfer, paid services, Cloudflare configuration changes, deployments, PR merge or production mutations.

## Next gates

1. Resolve the Pages-versus-Workers build-surface ownership decision.
2. Define a cryptographic attestation profile and issuer trust roots.
3. Add payload canonicalization/versioning and signed envelope verification.
4. Add privacy classification and retention enforcement.
5. Implement isolated read-only adapters only after per-provider approval and disposable-runner proof.
6. Measure adapter independence and lineage rather than assuming provider diversity means independence.
