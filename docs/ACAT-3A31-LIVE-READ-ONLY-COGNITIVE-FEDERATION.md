# ACAT 3A.31 — Live Read-Only Cognitive Federation

**Status:** Draft candidate; provider observations gathered read-only; runtime normalizer remains offline and deterministic.  
**Base:** ACAT 3A.30 / PR #57.  
**Date:** 2026-12-14.

## Purpose
Move from isolated provider adapters to a common observation mesh. GitHub, Cloudflare and Supabase expose different APIs and resource models; ACAT translates only allowlisted, non-sensitive facts into one versioned evidence envelope. The mesh detects stale evidence, missing provider coverage and non-observed states without taking corrective action.

## Architecture
1. Provider probes — authorized read-only calls, each with a source request ID and observation timestamp.
2. Evidence normalizer — strict provider/resource allowlist, safe fact projection, canonical digest.
3. Freshness evaluator — compares observation time to a caller-supplied UTC time and maximum age.
4. Drift/coverage evaluator — reports missing providers, stale observations and unavailable/error states.
5. Cognitive review — independent reasoning/evaluation can explain discrepancies, but cannot upgrade evidence status.
6. Approval boundary — any corrective action is a separate proposal and approval workflow.

## Lifecycle
OBSERVE → NORMALIZE → VALIDATE → FRESHNESS → COVERAGE → DRIFT → EVALUATE → REPORT → APPROVAL.

## Current read-only evidence sample
At 2026-12-14, the connected control-plane tools returned:
- GitHub repository `gluetechconclave-cell/kapay-revenue-os-deploy`: public, active, default branch `main`; exact PR #57 HEAD `1c8b2fce398aff0b28590f35e8c64303c3e34742`.
- PR #57: open, Draft, mergeable; three associated workflow runs completed successfully: registry validation, application JavaScript validation and browser/endpoint smoke.
- Cloudflare identity lookup succeeded. Separate Worker architecture observations show deployed Workers exist, but deployment configuration is not proof of source provenance or live business integration.
- Supabase project `kapay-revenue-os`: `ACTIVE_HEALTHY`, region `ap-southeast-1`; migration ledger returns 20 records.
- Supabase security/performance checks return two warnings: leaked password protection disabled; multiple permissive SELECT policies on `public.affiliate_payout_routes`.
- Active Edge Functions observed: `affiliate-click` v1 and `affiliate-postback` v2, both with `verify_jwt=false`. This is a security review item, not proof of exploitability.

The sample above is a point-in-time observation, not a continuously running monitor. No credentials, secrets, personal contact data or raw provider payloads are stored here. Exact API request IDs and account identifiers are intentionally omitted from this narrative.

## Evidence semantics
- `observed` means an authorized read-only call returned the stated facts at the recorded time.
- `unavailable` and `error` are explicit non-success states; they must never be interpreted as healthy.
- Freshness is relative to a caller-provided clock and max-age policy.
- SHA-256 digest detects content changes in canonicalized evidence; it does not authenticate the provider, signer or transport.
- Missing provider coverage makes the overall state degraded; absence of evidence is not evidence of health.

## Safety boundaries
- No provider invocation in the offline normalizer.
- No network, credentials, database writes, external writes or production mutations.
- Only GitHub, Cloudflare and Supabase are in the v1 provider allowlist.
- No automatic retry of ambiguous writes; this stage has no writes.
- No paid fallback and no automatic scope expansion.
- Keep Assistant Control Plane, Project Runtime Plane and Governance Plane separate.

## Implementation
- `scripts/acat-live-read-only-federation.rb`
- `tests/acat-live-read-only-federation-test.rb`
- `docs/schemas/acat-live-read-only-federation.schema.json`
- `docs/registry/ACAT-3A31-LIVE-READ-ONLY-COGNITIVE-FEDERATION.yaml`

The executable is a pure normalizer accepting a supplied snapshot; provider API calls remain in the authorized control plane. This separation avoids turning a documentation/normalization helper into a credential-bearing API gateway.

## Next
3A.32 should add signed provider provenance and a durable append-only evidence ledger only after key custody, retention, redaction and data-classification policies are approved. No live polling or scheduled jobs should be activated as part of this candidate.
