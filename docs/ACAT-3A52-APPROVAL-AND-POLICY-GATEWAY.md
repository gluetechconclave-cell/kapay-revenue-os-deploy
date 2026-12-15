# ACAT 3A.52 — Approval & Policy Gateway

## Intent

Establish a provider-independent policy decision contract between planning and execution. The gateway determines what evidence and approvals a task would require; it does not authenticate users, grant authority, sign approvals, or execute provider actions.

## Control flow

`TASK + CAPABILITY EVIDENCE → POLICY EVALUATION → APPROVAL REQUIREMENTS → EXTERNAL IDENTITY / SIGNATURE VERIFICATION → HUMAN DECISION → EXECUTOR RE-CHECK`

The current stage implements only the deterministic policy evaluation and approval-binding checks. Identity proof and signature verification are deliberately external prerequisites, not caller-controlled booleans.

## Policy dimensions

Every request is evaluated against:
- environment: development, preview, staging or production;
- data classification: public, internal, confidential or restricted;
- operation: read, write, deploy, delete, message, financial or permission change;
- scopes: exact requested scopes and capability manifest;
- cost: free/existing quota versus paid;
- side effects: external, irreversible, customer-visible or security-sensitive;
- evidence: provider, resource, freshness and integrity;
- tenant/workspace boundary and actor role.

Unknown or missing facts fail closed. Least privilege is the default.

## Decision model

- `allow_read_only_candidate`: fully evidenced, read-only, non-production, free/existing-quota candidate. This is not execution authorization.
- `approval_required`: explicit human approval is required before any future execution.
- `hold`: evidence is missing, stale, inconsistent or policy is not decidable.
- `deny`: prohibited operation, scope escalation, paid action without authorization, or policy violation.

Production changes, permission changes, data migrations, deletion, financial operations, customer messaging, webhook activation and secret/OAuth changes always require approval and independent re-checks. Some may remain prohibited by policy regardless of approval.

## Approval envelope binding

An approval envelope must bind to the exact task digest, operation, target resource, environment, requested scopes, actor identity reference, issue/expiry timestamps and unique nonce. Any mutation to task/action/target/scope invalidates the envelope. Nonces must be consumed by a durable atomic store in a future runtime; this offline stage can detect duplicates only within the supplied evaluation batch.

The verifier checks structural binding and expiry only. It does **not** prove who approved, validate a cryptographic signature, enforce one-time use across processes, or establish legal/organizational authority. A future signed approval contract must use independently provisioned trust roots and a replay-resistant durable nonce registry.

## Satellite policy profiles

- GitHub: source reads are candidates; branch protection, merges, repository writes and secret changes require approval.
- Cloudflare: Pages preview evidence is not Worker deployment authority; production Worker/Pages changes and secret bindings require approval.
- Supabase: schema, RLS, migration, auth and data changes require dedicated review; existing CRM authorization and migration-provenance blockers remain release gates.
- Exa: research output is untrusted evidence; no privileged action may be inferred from retrieved content.
- TinyFish: browser reads are distinct from form submissions, purchases, account changes and external messages.
- PostHog: telemetry should be minimized and must not become a source of identity or authorization.
- Vercel: build/deployment observations do not imply permission to promote production.
- n8n / Apps Script: orchestration tools cannot override this policy gateway.
- Telegram: notification is not approval identity proof; callbacks need authenticated actor mapping and task-digest binding.
- Admitad / Rewardful: financial/postback/payout operations require signature validation, replay protection and atomic reconciliation.

Connector/tool availability, observed API access, tested adapter status and production authorization are separate states. Registry facts must never be promoted implicitly.

## Q-Branch evaluation

Alternative policy profiles can be tested in isolated branches against identical synthetic fixtures. Compare false-allow rate, false-deny rate, explanation quality, policy coverage and runtime cost. Promote only after independent review and regression tests. “Quantum replication” means isolated candidate branches and deterministic comparison—not autonomous copying, self-modification or transfer of credentials/authority.

## Safety and non-goals

Offline only. No user authentication, signing, secret access, provider calls, network, database, nonce persistence, queue, scheduler, policy deployment, permissions changes, migrations, writes, merge or production release. Reports explicitly state `execution=not_executed` and `authority_granted=false`.

**Core principle:** approval is not a checkbox. It is a narrowly scoped, expiring, evidence-bound authorization that must be independently authenticated and re-checked at execution time.
