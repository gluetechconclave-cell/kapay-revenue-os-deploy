# ACAT 3A.19 — Federated Task Execution & Capability Gateway

**Status:** offline candidate; execution is intentionally disabled.  
**Branch:** \`feature/acat-3a19-federated-capability-gateway\`  
**Base:** 3A.18 verified head \`4db4caeaa5f7fe9cee19a383ca696cf4acc8a99f\`.

## Mission

Create one policy-aware planning surface for tasks spanning independent provider trust domains. ACAT describes what a provider can do, whether its evidence is fresh, which scopes are required, and whether a task may be proposed. The gateway does not inherit provider credentials or execute tasks.

## Capability model

Each provider observation is normalized to:
- provider identity and observed status;
- allowlisted capability identifiers;
- exact scopes;
- read-only classification;
- free or existing-quota cost class;
- evidence timestamp and optional latency.

A provider is eligible only when status is \`connected\` or \`tested\`, capability and scopes match exactly, access is read-only, cost is permitted, and evidence is fresh and not future-dated. Observed-only providers are not eligible for routing.

## Task planning

Tasks declare a capability, required scopes, and whether the task is a write. Candidate ordering is deterministic:
1. free before existing quota;
2. freshest evidence;
3. lower measured latency;
4. stable provider ID.

Write tasks are never automatically routed. They remain approval-required and have no selected provider. This candidate is limited to development, preview and test environments.

## Execution boundary

The output is a proposal, not an execution instruction. Every route has \`execution_status=not_executed\`. The plan explicitly declares:
- no provider invocation;
- no network access;
- no credential access;
- no external writes;
- no production mutations;
- no paid fallback.

A future executor must be a separately reviewed component with short-lived scoped credentials, provider-specific authorization, approval records, idempotency, bounded retries, audit correlation and a kill switch. A plan's digest is evidence of deterministic content, not proof of authorization or authenticity.

## Q-Branch experiments

Lean, Resilient and Scale variants can compete on identical synthetic scenarios. Compare route determinism, stale-evidence rejection, scope precision, latency ordering, cost discipline and failure isolation. Branches share fixtures only; never copy secrets, personal data, customer payloads or production permissions. Promotion requires exact-head CI, review and explicit approval.

## Cross-provider collaboration

- GitHub: workflow, check and pull-request observations.
- Cloudflare: Pages deployment and Worker inventory observations.
- Supabase: schema, migration and Edge Function observations.
- Automation satellites: job/run observations.
- AI providers: bounded inference capabilities, with model, policy, cost and data-classification metadata.

These are capability categories, not claims that every service is currently connected or authorized. The registry remains the source of declared integration contracts; evidence snapshots determine what has actually been observed.

## Governance

- Connect capabilities, not credentials.
- Correlation metadata never grants authorization.
- A provider's \`connected\` status is not blanket permission for every operation.
- Free-tier/existing-quota first; no paid action without explicit consent.
- Fail closed on stale evidence, missing scopes, unknown status or contract mismatch.
- No automatic failover across trust domains.
- No production activation from a Draft PR.

## Acceptance and next stage

The offline suite covers deterministic ordering, scope and capability matching, stale/future evidence, status and read-only gates, write approval, duplicate identities and no-side-effect assertions. The next candidate may design a durable task ledger and provider-specific execution adapters, but live execution remains gated until the project's CRM RLS, migration provenance, affiliate ingress/postback and Worker build blockers are resolved or explicitly accepted through a separate risk decision.

## Engineering position

**The gateway recommends; the policy boundary authorizes; the executor acts; evidence proves.** These responsibilities must remain separate.
