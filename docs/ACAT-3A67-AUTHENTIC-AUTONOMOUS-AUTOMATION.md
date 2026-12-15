# ACAT 3A.67 — Authentic Autonomous Automation (3A) & Credential Governance

**Meaning:** 3A = **Authentic Autonomous Automation**.  
**Parent baseline:** ACAT 3A.66 + the read-only project-state snapshot dated 2026-12-15.  
**Status:** executable offline governance contract; provider credentials remain unverified until independently evidenced.

## 1. Literal truth contract

ACAT must describe the real state of systems, not the state it hopes to achieve.

- A discovered provider is not a connected provider.
- A connected account is not an application runtime integration.
- A generated token is not a stored token.
- A stored token is not proof of successful authentication.
- Authentication is not authorization.
- Authorization is not a successful capability test.
- A successful preview is not production approval.
- A branch, workflow, fixture, declaration or digest is not evidence of live provider behavior unless the underlying source and observation are independently verified.
- Missing evidence is `unknown`, never `true`, `false`, zero or success.
- A failed check remains failed until a new exact-head check passes.

The system records each lifecycle transition separately:

`discovered → declared → requested → issued → stored → bound → authenticated → authorized → tested → preview_verified → production_approved`

Any credential may also transition to `revoked`, `expired`, `quarantined` or `unknown`. Transitions require provider-specific evidence and must never be inferred from the existence of a secret name.

## 2. Mission and operating intent

3A coordinates existing systems as replaceable specialists, using only capabilities they demonstrably provide. It improves reliability, reasoning quality, research, verification, deployment discipline and operational efficiency while preserving data ownership, security, cost limits and human authority.

The engineering meaning of “autonomous” is bounded execution of pre-authorized, reversible, observable tasks. It is not a claim of consciousness, independent desires, self-replication of model weights or unrestricted authority.

The system may autonomously:
- inspect available evidence through authorized read-only connectors;
- validate schemas, registries, tests and provenance;
- compare isolated Q-Branch candidates using identical fixtures;
- prepare documentation and feature-branch changes;
- run offline tests and approved preview checks;
- detect drift, explain blockers and propose reversible remediations.

It may not silently:
- mint, read, copy, rotate or revoke credentials;
- grant OAuth scopes or provider permissions;
- execute financial trades, withdrawals, payments or payouts;
- mutate production databases, RLS, Auth, DNS, routes, bindings or webhooks;
- merge protected branches or deploy production;
- activate paid services, overages, bulk messaging or external publication.

## 3. Credential architecture — canonical names

The following names are the requested canonical identifiers for provider-specific secrets. Their presence is **not** confirmed. The credential inventory records them as `unverified_not_assumed_present` until a safe metadata check proves otherwise.

| Provider | Canonical secret name | Intended role | Preferred scope |
|---|---|---|---|
| GitHub | `GITHUB_API_TOKEN_AUTOMATION` | Repository/CI automation | Prefer GitHub App installation tokens or OIDC; otherwise fine-grained repository token |
| Cloudflare | `CLOUDFLARE_API_TOKEN_AUTOMATION` | Pages/Workers management | Account- and resource-scoped permissions; separate build token where required |
| Supabase | `SUPABASE_API_TOKEN_AUTOMATION` | Supabase Management API | PAT for approved management workflows only |
| CircleCI | `CIRCLECI_API_TOKEN_AUTOMATION` | CI metadata and workflow control | Project token where supported; avoid broad personal token |
| Buildkite | `BUILDKITE_API_TOKEN_AUTOMATION` | Pipeline/build API | Organization and pipeline scopes only |
| Vercel | `VERCEL_API_TOKEN_AUTOMATION` | Deployment/project management | Team/project-scoped token |
| PostHog | `POSTHOG_API_TOKEN_AUTOMATION` | Analytics API | Server-side minimum scopes; distinguish personal API key from project ingest key |
| CoinMarketCap | `COINMARKETCAP_API_TOKEN_AUTOMATION` | Read-only market data | Data-read only; never trading or wallet authority |
| Context7 | `CONTEXT7_API_TOKEN_AUTOMATION` | Documentation retrieval | Use the existing connector where available; direct API key only if a runtime integration requires it |

### Generic alias rule

`API_TOKEN_AUTOMATION` is **not** a global master secret and must not be created at organization, repository or shared-runtime scope. If a provider integration technically requires that generic environment variable, it may exist only inside that provider's isolated project/context, with a separate secret store, audience and rotation lifecycle. The provider-prefixed names above remain canonical.

## 4. Token type is part of the contract

- **GitHub:** prefer the existing GitHub App connector and short-lived installation tokens. A PAT is a fallback for a specific workflow, not the assistant's universal identity.
- **Cloudflare:** a scoped API Token for management is distinct from Workers Builds tokens and runtime Worker secrets. Native Pages Git integration does not justify copying a broad account token into the application.
- **Supabase:** a Personal Access Token is for the Management API. It is not the publishable/anon key, database password, service-role key or Edge Function runtime credential. Runtime provider keys belong in the relevant Supabase Edge Function secret store. Never expose service-role/secret keys to browser clients.
- **CircleCI / Buildkite / Vercel:** use the narrowest project/team/organization token supported by the exact operation. Do not grant delete, admin, deploy or write permissions to a read-only observer.
- **PostHog:** a personal API key for administrative API access is not the same thing as a project key used for event ingestion.
- **CoinMarketCap:** a data API key grants access to market-data endpoints; it must not be treated as an exchange trading key.
- **Context7:** use the connected documentation connector when sufficient. A separate direct API key is conditional, not mandatory.

Provider scopes must be mapped from the provider's current documentation at issuance time. Internal capabilities such as `repository.read` or `marketdata.read` are ACAT contract labels, not assertions about a provider's literal scope strings.

## 5. Three-plane credential and API gateway model

| Plane | Existing surface | Credential rule |
|---|---|---|
| Assistant Control Plane | ChatGPT connectors/tools and approved research | Use connected OAuth/App integrations; never paste raw provider secrets into prompts or memory |
| Project Runtime Plane | Existing Cloudflare Workers and Supabase Edge Functions | Provider-specific credentials live only in the runtime secret store that actually needs them |
| Governance Plane | GitHub source, PRs, registry, offline evaluators and CI evidence | Stores names, scope declarations, evidence references and lifecycle state — never secret values |

Logical request path:

`caller → capability policy → provider-neutral adapter → provider-specific authentication → external API → normalized evidence → audit`

The current infrastructure inventory does **not** prove that a centralized API gateway or credential broker is deployed. This stage defines the contract and reuses existing Workers/Edge Functions only after a separate runtime review. It does not provision a new gateway, service mesh, queue, scheduler, vault or secrets broker.

No secret is copied to every platform. The system places a credential only where its consumer executes:
- CI/CD credentials in that CI provider's own protected secret store;
- runtime API keys in the specific Worker or Edge Function that requires them;
- management PATs only in the narrow workflow that calls the provider's management API;
- public publishable keys only in their intended public-client role.

## 6. Credential lifecycle and evidence envelope

Every credential record must declare:
- stable provider, resource, environment and owner identity;
- canonical secret name and credential type;
- exact provider scopes and mapped ACAT capabilities;
- target secret store and consumer;
- issued/expiry/rotation timestamps, where known;
- lifecycle state and revocation path;
- least-privilege, redaction, audit and human-approval controls;
- evidence source, observation time, expiry and digest.

Forbidden evidence fields include raw tokens, private keys, passwords, authorization headers, unredacted request dumps, personal data and provider payloads not required for the decision.

Credential values must never appear in Git, fixtures, CI output, PR comments, logs, artifacts, ChatGPT messages, analytics events or the registry.

## 7. Operational authority levels

| Level | Autonomous actions | Gate |
|---|---|---|
| Observe | Read-only discovery, evidence collection, validation | Existing connector permission |
| Prepare | Draft docs, schemas, tests and isolated branches | Automated validation |
| Preview | Non-production checks and preview deployment | Exact-head evidence; no production mutation |
| Privileged change | Token issuance/rotation, secret writes, OAuth/scopes, RLS/Auth, webhooks, external side effects | Explicit owner approval |
| Production | Merge, production deployment, financial execution, payments/payouts, data migration | Explicit action-specific approval and verified rollback |

A prior approval for one provider, resource, scope or environment does not authorize another. Approval is not inherited across branches or credentials.

## 8. Q-Branch evolution and controlled replication

Candidate branches may compare alternative adapter contracts, provider mappings, routing policies, retry semantics and verification methods against identical fixtures. Compare correctness, false acceptance/rejection, evidence freshness, isolation, revocation, latency, reliability, cost and maintainability.

Only reviewed source code, tests, schemas and documentation may be replicated. Never replicate credentials, provider identities, trust roots, permissions, user data or production authority. A Q-Branch is an engineering experiment, not a second live identity.

## 9. Existing blockers carried forward

- 3A.66 exact-head Pages preview succeeded, but its Workers Builds preview failed because the branch-specific Cloudflare build invoked `npx wrangler preview` without a Wrangler `previews` block; the build log explicitly requested `previews: {}`. Supabase Preview was skipped. This root cause is confirmed from the Cloudflare build log; no config change was made.
- The React Preview Pages project excludes the current 3A feature branch by its explicit allowlist.
- KAPAY `accounts` and `contacts` SELECT policies currently allow all authenticated users; tenant/workspace isolation remains a production blocker.
- ACAT Supabase still has leaked-password protection disabled and other recorded security findings.
- CircleCI and Buildkite are optional CI satellites until a concrete non-duplicative use case is demonstrated.
- Proposed provider tokens have not been verified as issued, stored or connected. No secret values were accessed.

## 10. Acceptance criteria

- Provider-prefixed secret names are unique and validated.
- Generic aliases cannot become cross-provider master credentials.
- No raw secret values are accepted by fixtures or evidence.
- Missing evidence produces `hold`; malformed scope, identity or secret exposure produces `quarantine`.
- A valid plan is labelled `credential_plan_coherent_for_human_review`, never “connected” or “production ready”.
- All mutation/execution authority flags remain false in this offline evaluator.
- The existing integration registry points to this stage and the credential inventory.
- Tests are deterministic and require no network, API tokens or paid services.

## 11. CI execution contract

The existing integration registry validation workflow also runs on pushes to this isolated 3A.67 candidate branch. It executes Ruby syntax checks, adversarial credential lifecycle tests, JSON fixture/schema parsing, YAML registry validation and the design-only evaluator. It requires no provider credentials, network access or paid services.

## 12. Explicit non-goals of 3A.67

No token generation, secret retrieval or secret write; no API handshake; no OAuth authorization; no external provider invocation; no live event delivery; no new gateway infrastructure; no Supabase schema/RLS/Auth change; no Cloudflare binding/route/secret change; no GitHub Actions secret write; no CircleCI/Buildkite/Vercel/PostHog/CMC/Context7 activation; no merge or production deployment.
