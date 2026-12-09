# Rewardful ingestion static review — 2026-12-09

Status: read-only source review. No runtime code, database schema, provider configuration, or Production resource was changed.

## Scope reviewed

- `supabase/functions/affiliate-postback/index.ts`
- `docs/sql/REWARDFUL-ATOMIC-EVENT-INGESTION-RPC-DRAFT.sql`
- `docs/sql/REWARDFUL-PROVIDER-LIFECYCLE-RECONCILIATION-DRAFT.sql`
- `docs/sql/REWARDFUL-LEDGER-TARGET-DRAFT.sql`
- `docs/sql/REWARDFUL-LEDGER-INTEGRITY-GUARDS-DRAFT.sql`
- `tests/rewardful-ledger-target-contract.sql`
- `docs/REWARDFUL-EVENT-TO-LEDGER-MAPPING-MATRIX-2026-12-09.md`

## Findings

### F-01 — Existing public affiliate postback is not a Rewardful webhook adapter

The current `supabase/functions/affiliate-postback/index.ts` accepts GET query parameters and a shared bearer token that may also be supplied as `?token=`. It does not read a raw JSON body, verify Rewardful's `X-Rewardful-Signature` HMAC, or validate the documented Rewardful event envelope. It must not be presented as Rewardful-compatible.

It performs conversion and commission writes as separate PostgREST requests. A successful conversion write followed by a failed commission write can leave a partial business result. It also converts monetary strings to JavaScript `Number`, which is not an acceptable exact-money boundary for ledger ingestion. The `duplicate_safe: true` response is not proof of atomic idempotency.

**Disposition:** retain as legacy compatibility only; do not onboard Rewardful or new providers through this handler. Any replacement must be a versioned POST raw-body HMAC adapter with one atomic database RPC and integer minor-unit strings/integers preserved exactly.

### F-02 — Atomic Rewardful RPC does not yet enforce provider event-type ↔ normalized-kind pairs

The draft `private.ingest_rewardful_event_v1` validates a KAPAY normalized `kind` allowlist (`sale`, `sale_adjustment`, `commission_adjustment`) but does not currently bind each `p_event_type` to exactly one allowed kind. Therefore a caller with service-role execution could pass a semantically mismatched event type and normalized kind.

**Disposition:** before adapter wiring, add a strict allowlisted pair matrix inside the RPC (not only in TypeScript), reject mismatches before receipt/business writes, and add negative SQL assertions for every cross-pair. The exact provider event mapping remains blocked on merchant payload evidence.

### F-03 — Provider lifecycle RPC validates commission states but not sale states

The lifecycle draft validates commission state against `pending`, `due`, `paid`, and `voided`. For `sale`, it currently accepts any non-empty state string. The target schema also declares `provider_state text not null` without a sale-state CHECK constraint.

**Disposition:** do not invent a sale-state allowlist. Confirm the authoritative sale state vocabulary from Rewardful docs and merchant deliveries, then enforce it in both the RPC and target schema and test unknown states. Until then sale lifecycle events remain disabled.

### F-04 — Lifecycle reconciliation is not yet atomically connected to receipt ingestion

The lifecycle RPC is a separate function and explicitly not called from `ingest_rewardful_event_v1`. A future adapter must not call the two RPCs in separate HTTP/database transactions.

**Disposition:** implement one database entry point that records the event receipt and applies or quarantines the corresponding immutable fact/lifecycle/adjustment within the same PostgreSQL transaction. Any exception must roll back the receipt and all business writes together; a deliberate quarantine must commit the receipt and quarantine outcome.

### F-05 — Refund semantics and stable refund identity remain unknown

The adjustment RPC can safely append an adjustment only when given a stable provider adjustment identity and an exact delta. The current evidence does not establish whether `sale.refunded` exposes cumulative totals or per-refund deltas, nor the stable refund object ID and correction semantics.

**Disposition:** no automatic refund mapping. Require redacted merchant deliveries for multiple partial refunds, repeated delivery, full refund, correction/reversal, and event replay before writing a normalizer.

### F-06 — Lifecycle tests cover core ordering but not the full adapter contract

Current disposable PostgreSQL tests cover stale-event protection, equal-timestamp tie-breaks, tombstones, missing watermarks, commission paid semantics, and independent-session concurrency. Remaining test additions before integration:
- event type ↔ normalized kind mismatch matrix;
- unknown sale state rejection after provider vocabulary is confirmed;
- lifecycle mutation + receipt commit/rollback in one RPC;
- immutable sale/commission identity mismatch across update events;
- same full watermark with identical values returns unchanged;
- all commission terminal/correction transitions supported by evidence;
- repeated refund identity with conflicting amount/currency/parent quarantines without a second ledger row.

## Recommended implementation sequence

1. Restore missing migration provenance and establish isolated staging schema; do not use Production as a test target.
2. Obtain redacted merchant webhook deliveries and lock the event field/state/refund contract.
3. Add event-type/kind matrix and lifecycle validation to the SQL boundary.
4. Consolidate receipt ingestion + business/lifecycle operation into one atomic database entry point.
5. Add the negative and concurrency tests listed above and run disposable PostgreSQL CI.
6. Build a new signed POST adapter that verifies HMAC over raw bytes before JSON parsing and passes only normalized allowlisted data.
7. Complete staging click → referral binding → sale → commission → refund reconciliation cycle.
8. Obtain explicit approval before any Production migration, function replacement, secret change, or deployment.

## Release status

NO-GO for Rewardful production onboarding and automatic refund processing. The current legacy GET handler is not a substitute for the Rewardful signed webhook adapter. The draft SQL remains review-only; no migration or Production operation was performed.
