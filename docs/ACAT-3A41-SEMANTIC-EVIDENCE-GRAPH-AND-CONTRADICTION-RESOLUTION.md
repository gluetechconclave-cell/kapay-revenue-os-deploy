# ACAT 3A.41 — Semantic Evidence Graph & Contradiction Resolution

**Status:** Draft offline evaluator; synthetic fixtures only.  
**Base:** 3A.40 Cryptographic Attestation & Issuer Trust.

## Why this stage

3A.39 standardized cross-provider evidence envelopes; 3A.40 verifies Ed25519 signatures against a pinned issuer registry. Neither alone answers the semantic question: which proposition does an evidence item support or refute, what other claims does it depend on, and where do sources conflict?

3A.41 introduces a deterministic graph of claims, evidence and typed relations. It is the semantic layer above the existing evidence and attestation contracts—not a new database, queue, memory store or source of truth.

## Graph contract

- **Claims** are explicit propositions with stable IDs.
- **Evidence** retains source/provider identity, observation and expiry times, and an upstream cryptographic-verification result.
- **Relations** are typed: `supports`, `refutes`, `depends_on`, `contradicts`, `derived_from`.
- Every relation endpoint must resolve to a declared node of the correct kind.
- Evidence must have provenance, be current at a fixed evaluation time and be marked cryptographically verified by the upstream gate.
- Support and refutation of the same claim, or an explicit contradiction edge, remain unresolved review items.

## Decision semantics

- `coherent_for_review`: graph is structurally valid, evidence is current and upstream-verified, and no conflict is represented. This is not a truth certificate.
- `hold`: missing, stale, unverified or conflicting evidence; no automatic resolution.
- `quarantine`: duplicate/invalid identities, unknown relation types, dangling references or malformed graph structure.

No majority vote, provider count, confidence score or signature is allowed to silently resolve a contradiction. Human review must record the resolution and its supporting evidence as a new, provenance-bound artifact.

## Q-Branch protocol

Parallel branches may build competing semantic graphs from identical, pinned inputs. Compare structural validity, provenance coverage, contradiction recall, false-conflict rate, determinism and reviewer outcomes. Transfer only versioned schemas, tests, graph specifications and reviewed knowledge artifacts with provenance and rollback. Do not transfer model weights, credentials, identities, trust, permissions, budgets or execution authority.

## System federation

- GitHub: source/CI evidence and reviewed graph artifacts.
- Cloudflare: deployment/build evidence; Pages and Workers remain distinct surfaces until topology is repaired.
- Supabase: authoritative application state and authorization boundary; no new graph tables or migrations in this stage.
- Exa/Context7/TinyFish: research/documentation/browser observations, each with source URL, retrieval time and licensing/permission metadata.
- PostHog: minimized aggregate telemetry only; no raw customer payloads.
- OpenSEO: attributed marketing observations, not ground truth.
- Binance/CoinGecko: public read-only market observations; no trading or wallet authority.

Provider names are intended adapter roles, not proof that deployed ACAT runtime adapters exist.

## Validation and limitations

The Ruby evaluator is offline and deterministic. It checks graph identity, relation typing, endpoint integrity, provenance, freshness, upstream cryptographic verification and contradictions. SHA-256 binds the report but does not authenticate issuers or prove claim truth. Source/provider diversity is not proof of independence. Upstream cryptographic verification is consumed as an explicit input and is not re-performed here.

## Safety boundary

No network/provider calls, credentials, DB writes, migrations, dispatch, runtime execution, automatic truth selection, knowledge promotion, authority transfer, deployment, paid services or production mutation. A coherent result only qualifies the graph for human review.

## Next evolution

3A.42 should establish cross-satellite benchmark and calibration contracts: labeled claim/evidence sets, contradiction recall, false-conflict rate, calibration, source dependence, freshness decay and reproducibility. 3A.43 can then compare Q-Branch strategies under identical budgets and safety gates. Live runtime remains blocked pending signed revocation-state, disposable-environment and Cloudflare Pages/Workers topology evidence.
