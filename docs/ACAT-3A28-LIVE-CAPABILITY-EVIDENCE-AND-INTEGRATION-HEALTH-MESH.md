# ACAT 3A.28 — Live Capability Evidence & Integration Health Mesh

**Status:** read-only evidence candidate; CI pending.
**Parent:** ACAT 3A.27 / PR #47.
**Branch:** `feature/acat-3a28-live-capability-evidence-health-mesh`.

## Purpose

Turn authorized provider observations into a consistent, auditable health picture without confusing inventory, reachability, authorization, successful execution and production approval.

## Evidence model

Each observation carries provider, resource, observed state, timestamp, freshness, declared capabilities, exact scopes, read-only flag, cost class, allowlisted metadata and a canonical SHA-256 digest. Secrets, tokens, credentials, customer records, raw environment variables and unfiltered provider payloads are excluded.

Freshness is computed against the observation time:
- fresh: age no greater than 24 hours;
- stale: older than 24 hours;
- future_dated: timestamp later than the evaluation time.

A digest detects accidental or unauthorized content changes; it is not a digital signature and does not independently prove the provider's identity.

## Evidence status semantics

- **observed:** an authorized read-only observation was returned.
- **active / inactive / failed:** state explicitly reported by the provider for that resource.
- **connected / tested:** not inferred by this mesh. These states require separate evidence and acceptance criteria.
- **production approved:** never inferred from health or CI.

Health aggregates describe observation freshness only. They do not claim end-to-end provider availability or successful business operations.

## Live read-only baseline — 2026-12-14

- GitHub PR #47: open, Draft, unmerged; exact HEAD `bbb146777a7f4642081911ce8abd7d0a167bbecf`; five primary CI workflows succeeded.
- Supabase project `kapay-revenue-os`: `ACTIVE_HEALTHY`, region `ap-southeast-1`, PostgreSQL `17.12.0.002`.
- Supabase migration ledger: 20 entries, latest version `20261206171051`.
- Supabase Edge Functions: `affiliate-click` v1 and `affiliate-postback` v2 active; both report `verify_jwt=false`. This is a security review item, not an automatic failure or proof of exploitability.
- Supabase public tables have RLS enabled in the inspected inventory. RLS enabled does not prove policy correctness. Existing CRM ownership/SELECT policy concerns remain release blockers.
- Cloudflare Worker source provenance and Git PR preview pipeline remain unresolved; Pages Preview success does not establish Worker PR Preview success.

This baseline is a concise record of observations, not a complete raw provider snapshot. Revalidate before relying on it as current.

## Integration health dimensions

1. Inventory presence — resource is discoverable.
2. Evidence freshness — timestamp and digest verified.
3. Contract integrity — schema/version accepted.
4. Authorization — exact provider scopes independently confirmed.
5. Reachability — a permitted health request succeeded.
6. Functional verification — a non-production contract test passed.
7. Release readiness — owner approval and release gates satisfied.

No dimension automatically promotes another.

## Q-Branch

- **Freshness branch:** timestamp windows and drift detection.
- **Integrity branch:** schema, digest, allowlist and secret-exclusion checks.
- **Resilience branch:** stale evidence, provider outage and recovery simulation.

All test fixtures are synthetic. Branches cannot copy credentials, user data or production authority.

## Governance and lifecycle

`DISCOVER → OBSERVE → NORMALIZE → REDACT → VALIDATE → SCORE → COMPARE → REVIEW → APPROVE`.

This stage ends at evidence normalization and health scoring. It does not activate webhooks, schedules, Workers, OAuth grants, database migrations, production routes or paid services.

## Next integration targets

GitHub, Cloudflare and Supabase are the first-party evidence sources. Exa/TinyFish, n8n/Apps Script, AI model providers and affiliate networks are capability candidates only until each has fresh authorization and execution evidence. Never label them connected based solely on architecture documentation.
