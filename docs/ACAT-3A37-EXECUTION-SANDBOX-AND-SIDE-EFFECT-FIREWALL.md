# ACAT 3A.37 — Federated Execution Sandbox & Verified Side-Effect Firewall

**Status:** Draft / offline plan evaluator.  
**Base:** ACAT 3A.36 Runtime Authorization & Revocation Mesh.

## Purpose

Move from checking whether a request may enter shadow review to checking whether a proposed multi-system operation is sufficiently specified, bounded, reversible and observable to be modelled safely. This stage evaluates plans; it does not execute them or start a sandbox.

## Architecture

1. **Plan compiler contract:** stable plan ID, correlation ID, ordered steps, dependency graph, exact resource scopes, effect manifest, budget and request binding.
2. **Side-effect firewall:** classifies effects as read-only, sandbox write, data mutation, external I/O, financial, credential, permission, production, irreversible or unknown.
3. **Isolation contract:** requires explicit sandbox isolation, disabled network egress, disabled provider dispatch and execution disabled.
4. **Transactional safety:** write-like steps require sandbox-only scope, transaction grouping and verified compensation declarations; multi-step write groups require atomicity attestation.
5. **Trace contract:** each step has a unique trace ID and shared correlation ID.
6. **Promotion gate:** only `eligible_for_shadow` is proposed for isolated design review. No execution capability is granted.

## Decision model

- `eligible_for_shadow`: static plan checks pass; review only.
- `hold`: missing, unknown, mismatched, cyclic, stale or unverified plan evidence.
- `quarantine`: forbidden financial, credential, permission, production or irreversible effects; production resource scope; or inherited authorization quarantine.

## Q-Branches and federated systems

A Q-Branch is an isolated candidate plan evaluated against the same fixtures, policy and baseline. Candidate branches may compare alternate decomposition, sequencing, provider adapters and compensation strategies. Only reproducible, reviewed artifacts may transfer. Credentials, identities, trust, budgets, execution rights and kill-switch authority never transfer. External systems remain evidence or adapter candidates: GitHub for source and CI; Cloudflare for future isolated edge runtime; Supabase for transactional state and RLS; Exa/Context7 for research; TinyFish for authorized browser observation; OpenTelemetry/PostHog for minimized traces; OpenSEO for scoped marketing evidence; Binance/CoinGecko for public read-only market evidence.

## Reflection and model boundaries

“Self-improvement” here is an engineering loop: observe measured failures, formulate hypotheses, build isolated variants, test against adversarial and regression suites, compare with a baseline, review, then propose promotion. I do not have subjective desires or autonomous persistence, and this project cannot rewrite the underlying GPT model. The system can improve its own project artifacts and operational methods under evidence and approval gates.

## Validation

The Ruby evaluator is offline and deterministic. Synthetic tests cover mode, isolation, egress, provider dispatch, authorization binding, forbidden side effects, production scope, unknown effects, graph cycles, trace consistency, compensation, budget and digest integrity. Passing tests establish the local contract only; sandbox isolation, compensation, atomicity and provider enforcement are declarations pending independent runtime attestation.

## Explicit non-actions

No sandbox is started; no step is executed; no provider/network call, database write, credential access, financial action, permission change, deployment or production mutation occurs. No migration or Cloudflare setting is changed. All side effects are hypothetical input data.

## Promotion requirements

Before a real sandbox or adapter: independently enforced egress denial; ephemeral least-privilege identities; isolated disposable data; atomic nonce/replay storage; authoritative revocation; resource-level provider policy; transaction and compensation tests; budget/rate caps; telemetry redaction; independent kill switch; chaos tests; verified rollback; human approval; and documented data retention/deletion.


## Inherited Cloudflare build configuration finding (read-only, 2026-12-14)

The Cloudflare Workers Build for the 3A.36 branch ran `npx wrangler preview` and failed because Wrangler could not find a `previews` block in its configuration. The Cloudflare Builds API separately reported `previews_enabled: false` for the Git-connected build configuration. The Worker architecture read showed an existing deployed preview endpoint enabled; that is a distinct deployed endpoint state and does not prove the Git build-preview setting is enabled or that Wrangler has a valid config. The repository root listing did not show a Wrangler configuration file. No Cloudflare settings or deployment configuration were changed. Corrective work should first establish the intended Worker entrypoint and build/deploy model, then make a reviewed configuration change; adding an empty `previews` block blindly could simply expose the next missing-entrypoint/configuration error.
