# ACAT 3A.53 — Satellite Adapter Runtime Contract

## Purpose

Define one provider-neutral adapter boundary so that GitHub, Cloudflare, Supabase and future satellites can be integrated without leaking provider-specific behavior into task planning, policy or governance.

This stage supplies a manifest contract and offline conformance validator only. It does not implement provider clients or execute capabilities.

## Layering

`CAPABILITY REGISTRY → ADAPTER MANIFEST → CONTRACT VALIDATION → POLICY GATEWAY → TASK LEDGER → FUTURE EXECUTOR`

Provider adapters must not grant authority. They expose a declared capability and produce bounded evidence. Policy and approval remain independent.

## Adapter manifest requirements

- stable adapter ID and semantic contract version;
- provider and resource allowlist;
- declared capabilities and exact scopes;
- input/output schema references;
- read-only flag and side-effect classes;
- data classification ceiling;
- cost tier and quota assumptions;
- timeout/retry/idempotency declaration;
- health and evidence freshness bounds;
- credential reference names only (never credential values);
- supported environments and explicit disabled-by-default state.

Unknown fields, unknown provider, wildcard scopes, undeclared side effects, paid tier without policy authorization, secret-like values and unsupported schema versions fail closed.

## Runtime contract

A future adapter invocation accepts a validated task envelope and a policy decision reference. It must:
1. revalidate task digest and exact capability;
2. verify policy and approval freshness;
3. enforce tenant/workspace boundary;
4. apply bounded timeout and retry budget;
5. redact secrets and minimize returned data;
6. emit an evidence receipt with provider request/reference IDs and timestamps;
7. never claim success without a provider receipt or independently verifiable result.

Adapter health is not authorization. A connected adapter is not necessarily tested; a tested adapter is not production-approved.

## Satellite mapping

- GitHub: repository, commit, workflow and PR read adapters; writes isolated behind explicit scopes and approvals.
- Cloudflare: Pages deployment and Worker metadata observation are distinct capabilities; no implied deploy authority.
- Supabase: project/schema/function observations; migrations, RLS and data writes remain blocked pending existing provenance and CRM authorization work.
- Exa/TinyFish: research and browser evidence adapters; fetched content is untrusted, browser submissions require approval.
- PostHog: aggregate telemetry only, with data minimization.
- Vercel: deployment/build observations only until account/project linkage is evidenced.
- n8n/Apps Script: workflow invocation must remain subordinate to the policy gateway.
- Telegram: notification capability separated from authenticated approval capability.
- Admitad/Rewardful: webhook and financial events require signature, replay and atomicity controls.

These are target contracts, not claims that every satellite is connected.

## Q-Branch conformance

Provider-specific adapter candidates should be implemented in isolated branches and tested against the same provider-neutral fixtures. Compare contract compliance, redaction, failure semantics, latency, quotas and recovery. Promote only after independent evidence and approval. Replicate tested contracts, never credentials, customer data or authority.

## Non-goals

No network, OAuth, secrets, provider calls, database, queue, scheduler, webhook activation, writes, production deployment, merge or paid actions. Offline validator output is conformance evidence only; `execution=not_executed`, `provider_mutations=false`.
