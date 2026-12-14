# Affiliate postback runtime compatibility audit — 2026-12-09

**Status: read-only code review; no runtime or Production changes.**

## Executive finding

The atomic SQL ingestion draft and its isolated PostgreSQL contract are substantially more mature than the currently checked-in Edge Function. The deployed-compatible handler in `supabase/functions/affiliate-postback/index.ts` is still a legacy GET/REST implementation and does **not** call the atomic RPC or the Rewardful signature verifier. The new verifier is tested independently, but is not wired into the request handler. Therefore the successful SQL and Deno tests must not be interpreted as evidence that the live postback path is secure or atomic.

## Verified source facts

1. `index.ts` accepts GET only and authenticates with a shared `AFFILIATE_POSTBACK_TOKEN` from either the Authorization header or `?token=`. Query-string token remains a leakage risk.
2. It reads query parameters, not an exact raw request body; there is no provider-specific signature verification in the handler.
3. It performs a click lookup, then a conversion upsert, then a separate commission upsert/PATCH through Supabase REST. These are separate network/database transactions; a commission failure can leave a conversion committed without its corresponding commission.
4. It accepts a caller-supplied `source` field and uses it as conversion source. Provider identity is therefore not pinned to a server-side adapter.
5. It accepts optional amount/currency and forwards optional notes. This does not satisfy the atomic RPC's normalized immutable financial identity contract.
6. It returns `duplicate_safe: true` based on REST upsert behavior, but there is no durable provider-event receipt ledger or raw-body digest in this handler. A conversion unique key is not equivalent to event-level replay/conflict detection.
7. `supabase/functions/_shared/affiliate-postback-verification.ts` implements Rewardful HMAC-SHA256 verification and explicitly marks other providers unsupported. Its tests validate the helper, but `index.ts` does not import or call it.
8. The atomic SQL draft `private.ingest_affiliate_conversion(...)` requires workspace-aware columns and receipt ledger absent from the live Production schema. It is a review-only draft and must not be called against Production.

## Required implementation sequence

1. **Keep live behavior unchanged** until the schema provenance gap is resolved and a disposable/staging workspace-aware schema is available.
2. Implement a new versioned POST endpoint/adapter path rather than silently changing legacy GET semantics. Read bounded raw bytes once, verify provider signature before parsing, derive provider identity from the route/adapter, and reject unsupported providers.
3. Normalize provider payload into a typed internal event. Do not accept workspace, direction, campaign, offer, click, commission ownership or provider identity as trusted caller fields.
4. Call exactly one server-side atomic RPC with provider event ID, SHA-256 digest of the exact raw body, resolved click reference and normalized conversion/commission facts. Never fall back to sequential REST writes if the RPC is unavailable.
5. Return 2xx only for accepted/duplicate outcomes; map digest or immutable-identity conflicts to a non-retryable response and transient DB failures to retryable 5xx. Avoid exposing internal IDs or SQL errors.
6. Keep legacy GET token compatibility explicitly time-bounded, disabled for new providers, with query-token redaction and a migration/retirement plan. Do not infer a provider signature format without its official specification.
7. Add handler-level tests (not only helper tests): signature failure causes zero DB calls; exact raw-body signature succeeds; unsupported provider fails closed; oversized body rejected; no query token accepted on new endpoint; event ID/digest passed unchanged; RPC unavailable causes no REST fallback; duplicate/conflict outcomes map correctly; transient RPC failure returns retryable 5xx.

## Existing isolated test coverage

The PostgreSQL contract currently covers first delivery, exact duplicate, changed-digest conflict, valid conversion lifecycle transition, rejected backward transition, cross-workspace attribution rejection, test-click rejection, rollback after simulated commission failure, disabled provider and browser privilege denial. This is useful database-level coverage, but it does not test concurrent deliveries or the Edge Function adapter.

## Release gate

**NO-GO for public provider onboarding and Production postback cutover.** Required first: recover/reconcile migration provenance, create a disposable workspace-aware schema, validate the atomic SQL there, wire the versioned signed POST adapter, run handler + concurrency tests, and complete provider test delivery. No Production schema, function, secret, webhook, or deployment was changed during this audit.


## CI evidence update — 2026-12-09

The isolated PostgreSQL atomic ingestion contract completed successfully on commit
`06c053f6033ae37dce8687c93c56dfe8824e3aaf` (GitHub Actions run
`48204266057`, job `postgres-contract`). All 10 workflow runs associated with
that PR head completed with `success`, including Tenant RLS, affiliate click,
affiliate enrollment, catalogue ownership, React quality gates, JavaScript
validation and release smoke tests.

This validates the checked-in single-session contract suite at that commit. It
does **not** validate parallel database sessions, the deployed Edge Function
adapter, provider signature wiring, Production schema compatibility, or a
Production release. A dedicated concurrency test remains outstanding. In
particular, same-event deliveries should prove one `accepted` plus one
`duplicate`; concurrent distinct event IDs for the same provider conversion
identity should prove no duplicate financial rows and that a losing transaction
does not leave a durable receipt. Until those tests exist, concurrency safety
must be treated as unverified even though the unique constraints and row locks
provide important safeguards.


## Atomic ingestion uniqueness preflight hardening — 2026-12-09

A further concurrency review identified an important prerequisite that the draft
must verify rather than assume: the unique identity key
`(source, external_conversion_id)` on conversions, and the unique
`conversion_id` key on commissions. Row-level `FOR UPDATE` cannot lock a
conversion row that does not yet exist. Under concurrent deliveries with
different provider event IDs but the same provider conversion identity, the
unique conversion index is the final database guard; the losing insert must
abort its transaction so its receipt is rolled back.

The atomic ingestion draft now has explicit preflight checks for both unique
indexes, in addition to global click_ref uniqueness. If either guarantee is
missing, the draft stops before creating the receipt ledger or RPC. This is a
review-draft change only; no live schema was inspected or changed by this
commit, and no claim is made that the current Production schema satisfies
these prerequisites.

The single-session CI contract uses these uniqueness constraints in its
fixture. Dedicated two-session concurrency coverage is still outstanding;
the preflight improvement is not a substitute for that test.
