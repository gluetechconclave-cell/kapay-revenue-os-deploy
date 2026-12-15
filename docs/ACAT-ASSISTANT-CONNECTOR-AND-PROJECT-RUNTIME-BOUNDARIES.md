# ACAT — Assistant Connector Plane vs Project Runtime Plane

Status: design and read-only observation note, captured 2026-12-15. No production changes.

## Why this boundary exists

The assistant's available connector tools are not automatically integrations deployed inside KAPAY Revenue OS. A connector can be callable in the assistant session while the project has no corresponding API adapter, OAuth grant, webhook, secret binding, runtime route or durable event consumer.

ACAT therefore tracks three separate planes:

1. **Assistant Collaboration Plane** — tools available to the assistant in the current session, including authorized provider connectors. These support research, inspection and user-directed operations.
2. **Project Runtime Plane** — adapters, credentials, queues, webhooks, Workers, Edge Functions and scheduled jobs actually configured in the KAPAY infrastructure.
3. **Governance & Evidence Plane** — registry, policy decisions, provenance, freshness, approval and audit evidence that prove what happened and under which authority.

No capability may be promoted from one plane to another by inference.

## Evidence vocabulary

| State | Meaning | What it does not mean |
|---|---|---|
| tool_available | A connector/tool surface is available in the assistant session | The project uses the provider |
| account_authorized | A read-only account identity call succeeded | All account resources are visible |
| resource_discovered | A named project/resource was returned by a provider | It is configured as a KAPAY dependency |
| observed | Sanitized point-in-time facts were retrieved | The integration was functionally tested |
| contract_validated | Static schema and synthetic tests passed | A live provider request succeeded |
| integration_tested | A bounded non-production end-to-end test succeeded | Production readiness |
| production_approved | Explicit governance approval and release gates passed | Unlimited future authority |

Missing evidence is `unknown`, not healthy. Search returning no results is `not_found_in_query`, not proof of global absence.

## Read-only observations captured on 2026-12-15

### GitHub

The repository `gluetechconclave-cell/kapay-revenue-os-deploy` is accessible through the authorized GitHub connector. ACAT work is represented by multiple open Draft PRs, including parallel capability-federation, authorization/RLS, live evidence and provider-attestation workstreams. These branches are not a single integrated release. PRs remain unmerged and must be reconciled by dependency and exact-head CI.

### Cloudflare

The authenticated Cloudflare profile lookup succeeded. This proves connector account access only. It does not prove that a particular Worker script, Pages project, Git build configuration, preview endpoint or production deployment is synchronized with a GitHub branch.

The Worker build plane and Pages deployment plane must be evaluated independently. A successful Pages Preview is not proof of a successful Worker build or deployment.

### Supabase

Project `kapay-revenue-os` (`oliyosohbvroweyywzhf`) was returned as `ACTIVE_HEALTHY`, region `ap-southeast-1`. The migration ledger contains 20 entries.

Two active Edge Functions were listed:
- `affiliate-click`, version 1, `verify_jwt=false`
- `affiliate-postback`, version 2, `verify_jwt=false`

These are public-ingress/security-review signals, not proof of exploitability. Review handler-level authentication, token placement, rate limits, abuse controls, request validation and data minimization before changing configuration.

Security Advisor observations:
- `auth_leaked_password_protection`: WARN; leaked-password protection disabled.
- `rls_enabled_no_policy`: INFO for `private.direction_memberships` and `private.user_roles`. This alone does not establish public exposure; inspect grants, schema exposure, helper functions and caller paths.

Performance Advisor observations:
- Two foreign keys on `public.user_affiliate_payout_profiles` lack covering indexes.
- `public.affiliate_payout_routes` has multiple permissive SELECT policies for authenticated users.
- Multiple unused-index observations exist. Unused-index findings require workload/window analysis before any removal.

No schema, RLS, Auth, Edge Function, secret, webhook or production resource was modified during this observation.

### Vercel

A project search for `kapay` returned zero matches. State: `not_found_in_query`. This does not prove that no Vercel project exists under another name, team, repository filter or account context. Do not create a duplicate project to resolve an incomplete search.

### Exa, TinyFish and PostHog

Connector tool surfaces are available in the assistant environment. That fact does not establish project-side credentials, a deployed adapter, a webhook, a scheduled monitor or an authorized KAPAY runtime integration. Treat each as `tool_available` only until a specific project resource and bounded test provide evidence.

### n8n, Apps Script, Telegram, Admitad and Rewardful

These remain candidate integration domains in the ACAT registry. No project-side runtime connection is asserted by this note. Messaging, partner callbacks, payouts and billable workflows remain disabled until their resource identity, scope, cost, security and approval contracts are established.

## Required adapter handshake

Every provider adapter must expose a bounded handshake with:
- provider and account identity (sanitized);
- exact resource identity and environment;
- adapter contract/version and operation class;
- requested scopes and data classification;
- quota/cost ceiling and hard-stop behavior;
- request correlation ID and observation timestamp;
- normalized result, freshness and evidence digest;
- explicit `execution` and `mutations` flags;
- approval state and known limitations.

Secrets, access tokens, raw customer records and private payloads must never enter the registry or evidence report.

## Integration maturity ladder

1. Discover tool surface.
2. Confirm authorized identity.
3. Discover the exact existing resource.
4. Validate adapter manifest and least-privilege scopes.
5. Run a read-only handshake and normalize evidence.
6. Run bounded preview integration tests with synthetic data.
7. Evaluate cost, freshness, reliability, security and rollback.
8. Obtain explicit approval for production capability.
9. Enable only the smallest approved operation set.
10. Continuously reconcile drift and revoke stale capabilities.

## Q-Branch replication policy

Parallel branches are experiments, not independent authorities. All candidates must share pinned fixtures, schemas and acceptance tests. A branch may contribute only verified code, tests, provenance and documentation. Never copy credentials, personal data, OAuth sessions, provider identities or production grants between branches.

## Release blockers retained

- CRM accounts/contacts ownership and SELECT RLS model requires a complete design and negative tests.
- Missing historical migration source files require provenance recovery; do not reconstruct SQL from migration names.
- Affiliate click ingress and postback contracts require live-schema reconciliation.
- Supabase Auth leaked-password protection and payout-route policy warnings require owner-reviewed remediation.
- Cloudflare Worker build/source mismatch must be resolved from the actual intended Worker entrypoint and deployment model, not by blindly editing Wrangler configuration.
- No Vercel project should be created until the existing account/team/resource search is conclusive.

## Current state

Assistant connector access: partially observed, provider-specific.  
Project runtime federation: not established for every listed provider.  
Evidence collection: point-in-time, read-only.  
Production mutations: none.  
Paid actions: none.  
Merge/deploy approval: not granted.
