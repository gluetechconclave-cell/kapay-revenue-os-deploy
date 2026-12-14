# ACAT 3A.33 — Federated Transaction Coordinator & Effectively-Once Protocol

**Status:** Draft / offline provenance and protocol design.  
**Base:** `feature/acat-3a32-transactional-runtime-readiness-gate` at `ab2c1c41b6adb37097fb1e6c5a9b03f68e3f97cd`.  
**Branch:** `feature/acat-3a33-federated-transaction-coordinator`.

## Mission

Move ACAT from federation of tools to federation of verifiable state transitions. The coordinator is the policy and evidence plane; each satellite remains a bounded execution domain. The protocol must explain every proposed effect, prove idempotency boundaries, preserve provenance, and fail closed under uncertainty.

## Stage 1 — migration source recovery

The Supabase project `kapay-revenue-os` was read-only inspected. The migration ledger contained 20 applied versions while the repository tree contained 12 source files. Eight source files were absent. The exact SQL text was recovered from `supabase_migrations.schema_migrations.statements[1]` and restored into `supabase/migrations/` on this Draft branch.

The provenance manifest records SHA-256 digests and byte lengths computed by PostgreSQL `pgcrypto` from the stored SQL text. Eight recovered files match their ledger SQL exactly. A follow-up comparison found that the other 12 pre-existing repository files do not match the ledger byte-for-byte. A conservative comment/whitespace normalization heuristic found seven candidates that normalize identically and five files with content differences requiring manual review. This heuristic is not a SQL parser and does not prove semantic equivalence.

The offline reconciler independently hashes all source files, verifies the eight restored files exactly, and reports the 12 legacy files as unverified. The overall report deliberately remains `hold` until those legacy sources are reconciled. The five content-difference candidates are: `20261206140202`, `20261206141050`, `20261206150920`, `20261206163622`, and `20261206165714`.

Recovery does not mean migration replay. The eight restored migrations are already applied in the database. **Do not apply them again.** Existing files are not overwritten automatically. No database writes or migration operations were performed.

## Stage 2 — transactional effect protocol

### Identity envelope

Every event proposal carries:
- `event_id`: stable logical event identity;
- `idempotency_key`: stable key scoped to tenant + domain operation + receiver;
- `payload_digest`: SHA-256 of canonical, minimized payload;
- `correlation_id`, `trace_id`, `parent_span_id`;
- `source_satellite`, `target_satellite`, `contract_version`;
- `occurred_at`, `issued_at`, `expires_at`;
- `data_classification`, `capability_scope`, `cost_ceiling`;
- `evidence_refs` and signature-attestation reference.

No credentials, tokens, full payment data, or unnecessary personal data belong in the envelope.

### Effectively-once, not global exactly-once

Exactly-once delivery across independent providers cannot be promised. ACAT instead aims for effectively-once business effects:
1. receiver validates identity, scope, expiry, digest and authorization;
2. a unique database constraint claims the idempotency key within the owning domain;
3. same key + same digest returns the previously recorded outcome;
4. same key + different digest is a conflict and enters quarantine;
5. domain mutation and its durable event record share one database transaction where possible;
6. external effects are emitted through an outbox and require receiver-side idempotency;
7. retries are bounded, leases expire, and exhausted/ambiguous work is quarantined;
8. reconciliation can prove the final state without silently repeating a financial or irreversible effect.

A ledger row alone is not exactly-once. The uniqueness constraint, transaction boundary, receiver semantics and recovery protocol jointly define the guarantee.

### State model

`proposed → validated → claimed → committed → acknowledged`

Exceptional paths:
- `duplicate_same_digest → return_prior_result`
- `digest_conflict → quarantine`
- `expired_or_unauthorized → reject`
- `transient_failure → bounded_retry`
- `retry_exhausted_or_unknown_effect → quarantine_and_reconcile`

No automatic retry may cross an unknown external side-effect boundary.

## Federation topology

- **ACAT CORE:** mission, policy, orchestration, approval and kill-switch governance.
- **GitHub:** immutable code/evidence history, review and CI; not production authority.
- **Supabase/PostgreSQL:** canonical transactional state, constraints, RLS and audit provenance.
- **Cloudflare Workers:** future constrained adapters/edge ingress; least privilege and explicit budgets.
- **OpenTelemetry:** trace propagation and causal linkage, not a business ledger.
- **PostHog:** minimized aggregate operational telemetry; never a source of truth.
- **Exa / Context7 / TinyFish / OpenSEO:** scoped research/documentation/browser/market observations with provenance and freshness.
- **Binance / CoinGecko:** public read-only market data only; no trading, wallet, custody or transfer authority.

Each satellite declares input/output schema, capability scope, data classification, evidence requirements, cost ceiling, timeout, retry policy, idempotency owner, rollback/compensation semantics and health SLO. Provider availability never implies permission to act.

## Existing-system reuse and unresolved blockers

- Existing unique indexes already protect affiliate click references, conversion external IDs and one commission per conversion. Do not create a competing global idempotency table without a proven cross-domain requirement.
- Existing affiliate postback code path and PR #15/#18 work need reconciliation before replacing anything. The current deployed write path was previously observed as separate REST operations; the proposed protocol must be mapped to the actual live function/edge handler before design approval.
- `private.direction_memberships` and `private.user_roles` currently have RLS enabled with no policies. Keep access denied by default; derive the intended role model from existing authorization helpers and tests before adding policies.
- PR #15 (atomic affiliate postback ledger) is still Draft and unmerged. It is a design input, not a deployed fix.
- Migration source restoration is now represented in this branch; the PR must pass hash reconciliation before any subsequent migration planning.

## Safety and authority

This stage performs repository writes only on a new Draft feature branch. It does not:
- apply migrations or run DDL/DML;
- modify RLS, grants, functions or data;
- dispatch events or invoke external providers;
- deploy Workers or publish production code;
- execute financial actions or transfer credentials/authority.

A verified migration report proves source parity only. It does not authorize migration application, runtime activation or isolated shadow execution. Human review and a separately approved readiness gate remain mandatory.

## Engineering reflection

I do not possess private desires or autonomous self-modification. ACAT operationalizes iterative improvement as explicit hypotheses, reproducible experiments, independent challenge, measurable regression checks and reversible promotion. “External embodiments” are specialized service contracts rather than copies of a model identity. “Quantum replication” is parallel replay and verified transfer of procedures—not literal self-copying. Competence, trust, credentials and permissions never transfer together.

**Design principle:** one event identity, one authoritative owner per state transition, one evidence chain, explicit effect boundaries, and no silent authority escalation.
