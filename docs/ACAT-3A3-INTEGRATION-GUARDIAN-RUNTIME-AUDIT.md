# ACAT 3A.3 — Integration Guardian Runtime Audit

**Date:** 2026-12-14  
**Mode:** read-only  
**Repository:** `gluetechconclave-cell/kapay-revenue-os-deploy`  
**Supabase project:** `oliyosohbvroweyywzhf`  
**Decision:** NO-GO for production integration changes until the gates below are satisfied.

## 1. Executive findings

This checkpoint inspected the live Supabase migration ledger, development branch metadata, deployed Edge Function metadata and the current deployed source of both affiliate functions. It also re-read the ACAT integration registry.

The inspection confirms that the database project is healthy while its development branch remains migration-blocked. Both affiliate Edge Functions are active with platform JWT verification disabled and rely on application-level authentication/validation. The source reveals material security and consistency concerns that must be addressed in a staged design, not by probing production.

No production request, database write, migration, secret change, deployment or provider activation was performed.

## 2. Supabase migration provenance

### Live metadata
- Primary project status: `ACTIVE_HEALTHY`.
- Development branch `main`: `MIGRATIONS_FAILED`.
- Preview project status: `ACTIVE_HEALTHY`.
- Production migration ledger: 20 entries.

### Production ledger snapshot

| Version | Migration name |
|---|---|
| 20261206063838 | initial_revenue_os_core |
| 20261206063848 | grant_private_policy_function_usage |
| 20261206063906 | tighten_function_access_and_indexes |
| 20261206063918 | remove_duplicate_contacts_index |
| 20261206134645 | create_affiliate_revenue_engine |
| 20261206135321 | add_affiliate_advertisers_tracking_payouts |
| 20261206140202 | add_affiliate_click_id_parameter |
| 20261206140300 | drop_duplicate_affiliate_click_ref_index |
| 20261206141050 | affiliate_postback_idempotency |
| 20261206141106 | affiliate_commission_conversion_unique |
| 20261206150920 | create_affiliate_applications_registry |
| 20261206152526 | affiliate_application_profiles_per_entity |
| 20261206160503 | affiliate_foreign_key_indexes |
| 20261206162400 | index_tasks_opportunity_fk |
| 20261206163622 | revoke_anon_access_affiliate_tables |
| 20261206164200 | restrict_private_helper_function_execute |
| 20261206165714 | create_user_financial_profile_and_payout_routes |
| 20261206170700 | create_user_affiliate_payout_profiles |
| 20261206170926 | add_unique_user_partner_payout_profiles |
| 20261206171051 | scope_affiliate_payout_instrument_to_owner |

### Repository provenance status
- The exact final migration file `supabase/migrations/20261206171051_scope_affiliate_payout_instrument_to_owner.sql` was retrieved from the repository's `main` branch. It creates an owner-scoped `FOR ALL` policy for payout profiles and validates ownership of the linked financial instrument.
- A direct lookup of the expected initial migration path `supabase/migrations/20261206063838_initial_revenue_os_core.sql` returned 404. This is not sufficient evidence that the migration is absent: the complete directory listing and historical source may require a different path or branch.
- Therefore a complete version/hash reconciliation is **not yet possible**. No migration was fabricated or applied.

### Required next action
Obtain a complete file inventory for all migration directories and relevant branches, then compare every production version against source filename, content hash, dependency order and branch history. Investigate the exact development-branch failure log. Do not reset, rebase, merge or apply migrations until the discrepancy is explained.

## 3. Live Edge Function inventory

| Function | Version | Status | Platform JWT verification | Source SHA-256 |
|---|---:|---|---|---|
| affiliate-click | 1 | ACTIVE | false | `1543d61443dd7aca0a2c6287310da17dbe9300ed9002d1490fcb13cae402b080` |
| affiliate-postback | 2 | ACTIVE | false | `989b6c035d7dbd6f0c3e88f35a13dbad453f939e63b5784bf1359ab3901c99b0` |

Because `verify_jwt=false`, the application-level controls are the security boundary. This can be appropriate for signed partner webhooks, but only if each provider's authentication is robust, scoped and independently verified.

## 4. affiliate-click v1 — observed behavior and risks

### Observed behavior
- Accepts `GET` and `OPTIONS`.
- Checks browser `Origin` against the Pages production origin.
- Reads a tracking link by tracking ID using a server-side Supabase secret key.
- Validates destination protocol as HTTPS and rejects embedded URL credentials.
- Generates a click reference, writes a row to `affiliate_clicks`, then returns a 302 redirect.
- Marks inserted events with `is_test: false`.

### Risk assessment
1. **No sender authentication:** a request without an Origin header is not rejected by the Origin check. CORS is a browser policy, not server-to-server authentication.
2. **Public write surface:** an attacker who obtains or guesses a valid tracking ID may be able to generate non-test click events. Rate limiting, bot controls, abuse monitoring and trusted-ingress policy need review.
3. **GET causes a business write:** scanners, preview fetchers and link unfurlers can trigger side effects. This behavior must be explicitly accounted for in the product contract.
4. **No durable abuse/idempotency control visible in this handler:** a new UUID is generated for every accepted request; repeated requests create distinct click rows.
5. **Destination governance:** HTTPS validation is present, but domain/partner allowlisting and redirect policy should be reviewed against business requirements.

### Safe remediation design
- Keep current production endpoint unchanged during design.
- Define a trusted ingress contract with signed server-to-server requests or an equivalent verifiable mechanism.
- Add bounded rate limits and abuse controls at the edge.
- Decide whether link previews/bots should create clicks; introduce explicit classification and filtering.
- Use synthetic isolated tests for invalid signatures, absent identity, replay, rate limits and redirect validation.
- Do not route traffic to a new Worker until its contract matches the live schema and current attribution semantics.

## 5. affiliate-postback v2 — observed behavior and risks

### Observed behavior
- Accepts `GET` and `OPTIONS`.
- Accepts a shared token from either the Bearer Authorization header or URL query parameter `token`.
- Compares the token using a constant-time-style character XOR loop after checking equal length.
- Looks up the click reference.
- Upserts a conversion using conflict key `source,external_conversion_id`.
- Then separately upserts or updates the commission record.
- Returns a conversion ID and a `duplicate_safe` marker.

### Risk assessment
1. **Query-string credential exposure:** URL tokens can be retained in browser history, reverse-proxy/access logs, analytics, referrers or support traces. Header-only transport is preferable where the provider supports it.
2. **Shared secret model:** a single shared token is not provider-specific signature verification. It offers limited replay/context binding and complicates rotation and attribution.
3. **GET side effects:** financial records are changed by a GET request, increasing accidental-trigger and logging risks.
4. **Non-atomic multi-request flow:** conversion and commission writes occur in separate REST calls. A conversion can succeed while commission persistence fails, leaving a partial state.
5. **Replay and conflict semantics:** conversion upsert provides a uniqueness-based duplicate control, but it does not alone prove payload conflict detection, replay-window enforcement or safe handling of changed statuses/amounts.
6. **No explicit provider signature verification in this handler:** provider-specific HMAC/signature validation and timestamp checks should be enforced by a provider adapter before normalized ingestion.

### Safe remediation design
- Preserve the live endpoint until a versioned replacement contract and compatibility plan are approved.
- Prefer provider signatures (HMAC or provider-native verification) with timestamp/replay-window checks.
- Use Authorization headers where supported; if a provider only supports query credentials, isolate the exception and redact URLs at every logging/telemetry layer.
- Move financial state transitions into one database transaction/RPC or equivalent atomic operation.
- Detect same external ID with conflicting payloads; do not silently overwrite immutable attribution facts.
- Maintain immutable event/audit records and explicit refund/reversal transitions.
- Build synthetic tests for duplicate, replay, conflicting payload, partial failure and concurrency.
- No production test events.

## 6. Cross-system implications

### GitHub
- Store versioned contracts, migration sources, adapter code and tests.
- Require CI checks for schema compatibility, security invariants and source provenance.
- Treat draft PR stacks as candidate work, not deployed behavior.
- Reconcile overlapping PR changes before accepting any ingress or postback redesign.

### Cloudflare
- Edge ingress may enforce coarse abuse controls and route verified requests.
- Cloudflare configuration is not proof of sender identity unless a cryptographic or platform-authenticated contract exists.
- Do not activate a candidate Worker until its deployed bindings, caller paths, secrets and data boundaries are reviewed.
- Keep preview and production environments separate.

### Supabase
- Remains the system of record for affiliate clicks, conversions and commissions.
- Enforce atomic financial state changes inside the database boundary.
- Maintain tenant/direction ownership and least-privilege RLS.
- Resolve migration provenance before changing schema or policy.

### AI and automation satellites
- AI may classify, summarize and recommend; it must not authorize payouts, financial state transitions or credential changes.
- Automation runtimes should call the same versioned contracts rather than bypassing them.
- Notifications should carry correlation IDs and minimal operational metadata, never secrets or full financial/customer payloads.

## 7. Contract harness — required synthetic test matrix

| Area | Positive case | Negative / adversarial case |
|---|---|---|
| Authentication | valid provider signature | absent/invalid signature |
| Freshness | timestamp inside allowed window | stale/future timestamp |
| Replay | first event accepted | repeated nonce/event ID rejected or deduplicated |
| Idempotency | same event and same payload | same external ID with conflicting payload |
| Atomicity | conversion + commission committed together | forced commission failure rolls back full transaction |
| Authorization | approved provider and direction | unknown provider / unauthorized direction |
| Input validation | valid currency, amount and identifiers | malformed amount, URL, ID or status |
| Rate control | normal bounded traffic | burst / abusive traffic throttled |
| Privacy | redacted structured logs | token/secret absent from logs and URLs |
| Tenant isolation | authorized workspace | cross-workspace access denied |
| Schema evolution | supported current version | unknown incompatible version quarantined |

Tests must run offline or against an isolated preview database with synthetic fixtures. Do not call live production write endpoints.

## 8. Updated status and release gates

| Capability | Status | Evidence / gate |
|---|---|---|
| GitHub source and branch access | connected | repository read and feature-branch documentation write |
| GitHub → Cloudflare Pages Preview | tested (historical exact SHA) | successful deployment metadata; browser smoke not independently verified |
| Supabase primary project | configured / healthy | project metadata and ledger read |
| Supabase development branch | degraded / blocked | `MIGRATIONS_FAILED` |
| affiliate-click v1 | configured / live | source read; security and abuse contract needs hardening |
| affiliate-postback v2 | configured / live | source read; credential transport and atomicity need hardening |
| Cloudflare Worker satellites | discovered | diagrams inspected; ownership/call path/traffic not fully proven |
| Telegram / Google / n8n / Apps Script | discovered | no authenticated connection test in this checkpoint |
| AI provider gateway | discovered | no unified provider gateway verified |

## 9. Explicit no-go decisions

Until the required evidence and tests exist:
- do not test affiliate-click or affiliate-postback by sending production requests;
- do not enable the candidate trusted-ingress Worker;
- do not activate Admitad, Rewardful or other affiliate providers;
- do not rotate or replace live secrets as part of this audit;
- do not modify RLS, schema, migration history or Supabase branch state;
- do not merge draft PRs or change production deployments;
- do not treat a successful build as proof of end-to-end data-plane correctness.

## 10. Next implementation slice

The next safe engineering slice is a branch-only, offline contract harness that models the existing live semantics and tests the proposed security/atomicity invariants. Reuse existing PR work for provider signatures, atomic postbacks and trusted ingress; first reconcile changed files and dependencies to avoid duplicate or conflicting implementations.

**Exit criterion:** all synthetic contract tests pass, the migration provenance gap is explained, and the implementation has a preview-only validation path. Production approval remains a separate decision.
