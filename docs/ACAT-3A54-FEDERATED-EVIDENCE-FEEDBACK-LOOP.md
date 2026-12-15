# ACAT 3A.54 — Federated Evidence Feedback & Cross-Satellite Learning Loop

**Status:** Draft; offline reconciliation and human-review packet only.
**Parent:** 3A.53 Federated Meta-Learning Calibration.
**Execution:** no network, model/provider calls, credentials, persistent writes or live dispatch.

## Purpose

Connect the output of cognitive satellites into a bounded evidence-feedback loop. The objective is to make learning reusable across Cognitive, Research, Memory, Evolution, Alignment and Verification without allowing an unverified answer, popularity signal or repeated claim to become shared knowledge.

## Feedback envelope

Each feedback event carries immutable event ID and per-satellite sequence; claim and satellite IDs; disposition (support, refute, insufficient); evidence digest; upstream trust-attestation and privacy-attestation report digests; minimized source references; reviewer identity and independent-review assertion; bounded confidence.

The manifest pins the feedback batch, policy version, claim registry, satellite registry and minimum evidence thresholds. This evaluator checks digest shape and references only. It does not re-verify upstream signatures or establish that reviewers, sources or organizations are truly independent.

## Reconciliation and decisions

1. Validate manifest, identities, sequence uniqueness, event IDs and digest formats.
2. Reconcile feedback by claim, preserving each source and satellite reference.
3. Require minimum event count, distinct source IDs, distinct satellites and at least two declared independent reviewers.
4. If support and refute coexist, preserve the conflict and return hold. Never resolve by majority vote.
5. If any feedback is insufficient, retain the uncertainty and return hold.
6. Only a consistent, sufficiently diverse evidence set can become a candidate disposition for human knowledge review.
7. Produce a deterministic report digest and explicit non-authority statement.

A feedback_coherent_for_human_knowledge_review result means a review packet is structurally coherent. It is not a truth verdict, accepted knowledge, model training instruction or permission to write Memory.

## Satellite interaction

- Cognitive emits claim/task references and uncertainty.
- Research contributes source-linked evidence and counter-evidence.
- Verification checks provenance, signatures and contradictions through existing 3A.39–3A.51 gates.
- Evolution compares independent Q-Branch interpretations under pinned benchmarks.
- Alignment binds review to current mission/policy version and data classification.
- Memory may consume only a separately approved knowledge-review artifact through a future write adapter; this stage is read-only and writes nothing.
- External AI providers, Exa, TinyFish, GitHub, Cloudflare and Supabase remain replaceable capability-scoped services. Their responses are evidence inputs, never authority.
- GitHub is the versioned artifact/CI layer; Cloudflare Pages and Workers remain separate; Supabase remains the existing system of record. No parallel database, event bus, scheduler or model registry is introduced.

## B​​ounded self-improvement

ACAT may propose improved evidence schemas, task decompositions, prompts, adapters, evaluation suites, source-quality checks, observability and Q-Branch hypotheses. Reusable learning is transferred as versioned, provenance-bound artifacts after verification and owner review—not as an opaque copy of model weights or agent identity.

No autonomous online learning, memory writes, knowledge promotion, route changes, provider calls, dispatch, trust/permission/budget mutation, model updates, merge, deployment or production mutation is authorized.

## Adversarial coverage and limitations

Tests cover duplicate event IDs and satellite sequences, invalid attestation digests, unknown satellites, confidence range violations, missing reviewer quorum, insufficient sample/provenance and support/refute conflict. Distinct satellite IDs and source IDs do not prove organizational independence. A digest is an integrity reference, not proof of truth. The evaluator does not authenticate signatures; upstream gates remain authoritative for that task.
