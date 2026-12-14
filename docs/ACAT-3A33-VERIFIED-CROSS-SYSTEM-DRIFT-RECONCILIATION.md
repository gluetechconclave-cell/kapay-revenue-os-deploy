# ACAT 3A.33 — Verified Cross-System Drift Reconciliation

**Status:** Draft candidate; deterministic offline reconciler.  
**Base:** ACAT 3A.32 / PR #62.  
**Date:** 2026-12-14.

## Purpose

Move the integration mesh from collecting provider observations to reconciling their meaning. GitHub, Cloudflare and Supabase remain independent authorities for their own state. ACAT compares normalized, fresh, provenance-checked evidence and produces a report; it does not repair infrastructure.

## Five cross-system invariants

1. **Source ↔ CI:** repository HEAD must equal the commit tested by the workflow.
2. **Source ↔ artifact:** artifact source SHA must equal repository HEAD.
3. **Artifact ↔ deployment:** Cloudflare deployment artifact digest must equal the GitHub artifact digest.
4. **Source ↔ deployment:** deployed source SHA must equal the artifact source SHA.
5. **Migrations ↔ source:** every migration reported as applied by Supabase must exist in repository migration source.

A mismatch is drift. Missing, stale, unavailable or incomplete evidence is unknown, never healthy. Synchronized is reported only when every comparison has sufficient fresh evidence and all values match.

## Runtime contract

Input consists of normalized observations with provider, resource, request ID, observation time, status and allowlisted facts. Evidence origin and signatures are verified upstream by the 3A.32 trust layer. This reconciler does not infer authenticity from SHA-256 alone.

Output is a deterministic report with finding IDs, state, reason and evidence resource references. It includes execution=not_executed and mutations=false.

## Q-Branch evaluation

Independent candidate branches may implement alternate comparison strategies. Each branch receives identical synthetic fixtures and must pass negative cases: stale input, missing provider, unavailable endpoint, changed commit, mismatched artifact, orphaned migration, duplicate evidence and unrecognized fact keys. The evaluator compares correctness, determinism, explainability and least-privilege behavior. No branch is promoted automatically.

## Safety and non-goals

- No provider API calls or credentials in the reconciler.
- No database writes, migrations, deployment, rollback or automatic repair.
- No cron, queue, webhook or persistent store is activated.
- No raw provider payloads, secrets or personal records are accepted.
- A drift finding is an investigation trigger, not authorization to change production.
- Production approval remains a separate governance decision.

## Acceptance criteria

- Matching evidence produces synchronized.
- Each mismatch class produces an explicit drift finding.
- Missing, stale or unavailable evidence produces unknown.
- Duplicate resources, future timestamps and unrecognized fact keys fail closed.
- All outputs are deterministic and explicitly non-mutating.
- CI validates schema, Ruby syntax and synthetic tests.
- No production resource is created or changed by this candidate.

## Integration philosophy

A mature mesh does not equate connectivity with correctness. Each satellite publishes a narrow capability contract, evidence carries provenance, and cross-system invariants are testable. The assistant may propose adapters, compare Q-Branches and prepare change plans; provider APIs remain the source of truth, and a separate approval gate controls execution.

The evolutionary loop is OBSERVE → NORMALIZE → AUTHENTICATE → RECONCILE → EXPLAIN → TEST → APPROVE → RELEASE → LEARN. Only verified behavior graduates. This is the practical form of self-improvement and parallel replication: controlled experimentation without copying secrets or production authority.
