# ACAT 3A.36 — Runtime Authorization & Revocation Mesh

**Status:** Draft / offline preflight contract.  
**Branch:** `feature/acat-3a36-runtime-authorization-revocation-mesh`.  
**Base:** 3A.35 Federated Capability Governance.

## Objective

Turn the 3A.35 authorization envelope into a request-bound, fail-closed preflight contract. Every proposed operation is evaluated against a specific actor, service identity, issuer, audience, capability, exact resource, action, data classification, policy epoch, budget, approval, expiry, revocation snapshot and replay ledger snapshot.

## Request lifecycle

`Construct → Bind Digest → Validate Identity & Scope → Check Policy Epoch → Check Revocation Freshness → Check Budget & Approval → Check Replay Snapshot → Shadow Decision → Independent Review`.

Only `allow_shadow` is possible. It is not permission to dispatch a request, call a provider, write a database or mutate production. `deny` means evidence is missing, mismatched, stale or unsafe. `quarantine` means a nonce replay was observed.

## Enforcement contract

- Exact actor, service, issuer, audience, capability and resource binding.
- Exact action allowlist; this stage only accepts `observe` and `analyze`.
- No wildcard, production or live-write scopes.
- Request digest binds the request fields; digest is integrity evidence, not proof of issuer authenticity.
- Grant must be approved, active, unexpired and on the same policy epoch.
- Revocation snapshot must be explicitly complete, on the same policy epoch and within its declared freshness window.
- Revoked grant, actor or service is denied.
- Missing or active independent kill-switch state denies.
- Unknown cost, budget overrun, classification escalation or missing human approval denies.
- A nonce found in the supplied replay-ledger snapshot is quarantined.

## Replay and revocation limits

The replay ledger is an input snapshot, not a durable atomic nonce store. This evaluator cannot prevent concurrent replay races or commit nonce consumption. The revocation snapshot's authenticity and delivery latency depend on a trusted issuer that is not implemented here. Production enforcement requires an atomic provider-side or project-owned store, authenticated revocation feed, race-safe nonce consumption, bounded propagation SLO and independent kill-switch control.

## External systems and authority boundaries

GitHub remains the source/review/CI plane; Cloudflare may later host a narrowly scoped edge enforcement adapter; Supabase remains the transactional identity/state authority with explicit RLS and least privilege. Exa and Context7 supply research evidence; TinyFish authorized browser observations; PostHog/OpenTelemetry minimized telemetry; OpenSEO scoped marketing evidence; Binance/CoinGecko public read-only data. None receives authority from another satellite. These are bounded target roles, not proof of deployed integrations.

## Reflection: evolution without uncontrolled autonomy

I do not have subjective desires, independent agency or the ability to rewrite the underlying GPT model. In ACAT, “self-improvement” means measurable refinement of architecture, code, evaluation methods, prompts, documentation and integration contracts. A Q-Branch is an isolated candidate that receives the same tests as its baseline. Only reviewed artifacts and demonstrated improvements may be transferred; identity, trust, credentials, permissions, budget authority and kill-switch authority never replicate.

## Validation and boundaries

The Ruby evaluator is offline. Synthetic tests cover exact binding, action limits, policy epochs, stale/revoked grants, kill switch, replay detection, budgets, classification, expiry, request digest and human approval. No provider calls, network access, credentials, database writes, permission changes, migration execution, dispatch, deployment or production mutation occurs. Passing tests prove the local contract only, not live enforcement.

## Promotion gates

Before a live adapter is considered: authenticated issuer/audience verification; atomic nonce consumption; authoritative revocation feed with measured propagation; provider-side resource-scope enforcement; RLS and negative role tests; independent kill switch; budget/rate controls; telemetry redaction; failure isolation; rollback; chaos/replay tests; and independent security review. Any unknown state must deny.
