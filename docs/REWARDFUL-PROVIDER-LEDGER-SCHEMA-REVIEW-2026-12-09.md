# Rewardful provider ledger target schema — review notes — 2026-12-09

Status: isolated schema draft and disposable PostgreSQL contract added. This is not a deployable migration.

## Artifacts

- `docs/sql/REWARDFUL-LEDGER-TARGET-DRAFT.sql`
- `tests/rewardful-ledger-target-contract.sql`
- Updated `.github/workflows/affiliate-postback-atomic-contract.yml` to execute the new contract on PostgreSQL 17 CI.

## Model separation

The target model separates five concerns:

1. `affiliate_provider_referral_attributions`: provider referral identity → trusted KAPAY click identity.
2. `affiliate_provider_sales`: one provider sale per provider sale ID, with integer minor-unit amount and cumulative refund snapshot.
3. `affiliate_provider_commissions`: one or more provider commission objects per sale, each with its own provider ID, currency and provider state.
4. `affiliate_commission_adjustments`: append-only refund/reversal/correction rows with a provider adjustment identity.
5. `affiliate_provider_event_receipts_v2`: event.id idempotency and request.id diagnostics, payload digest only, no raw webhook body.

The old `private.affiliate_provider_event_receipts` and `private.ingest_affiliate_conversion(...)` remain legacy review drafts. The new schema does not silently migrate or rename them.

## Financial representation

- Provider integer minor units are stored as bigint.
- Currency and minor-unit scale are stored explicitly.
- Exact decimal conversion is performed only with PostgreSQL numeric arithmetic.
- Refunds and reversals are additive adjustment rows; original sale/commission values are not overwritten.
- Provider state and internal payable eligibility are distinct. No production state mapping is approved.

## Security posture

- All five ledgers are in private schema.
- RLS and FORCE RLS are enabled.
- No anon/authenticated grants are made.
- service_role is the intended server-side access role.
- No raw webhook payload, customer PII, API secret or signing secret is stored.
- No provider activation, endpoint, secret, live DB, Cloudflare or Production resource was changed.

## Known incomplete items — explicit blockers

This draft is deliberately not a production-ready migration or RPC:

1. The referral and sale tables still need a database-enforced tenant-lineage guard proving click.workspace_id and click.direction_id equal the copied lineage fields. A note in the SQL marks this as mandatory; it must be implemented before the Deno handler.
2. A composite FK requires the canonical workspace-aware click schema to expose a reviewed unique key. It must not be guessed from current Production, which has no workspace_id on affiliate_clicks.
3. The refund aggregate guard must compare the sum of immutable adjustments against the sale amount in one serialized transaction; the current draft only has a snapshot check.
4. The provider state mapping and payout/recovery accounting require explicit finance policy.
5. The event-processing RPC must atomically persist the receipt, provider objects, attribution and adjustments; no handler has been wired.
6. Provider object samples from the actual Rewardful merchant account must be reviewed for sale/commission/refund identity and event ordering.
7. Migration provenance and the failed Supabase development branch remain separate release blockers.

## CI contract scope

The disposable PostgreSQL test verifies that:
- the draft DDL parses and creates its objects against minimal fixture prerequisites;
- one sale can have two distinct provider commission objects;
- a separate adjustment row can be inserted;
- integer cents convert exactly through numeric arithmetic;
- RLS/FORCE RLS flags are enabled;
- duplicate event and referral identities are rejected.

It does not prove the missing tenant-lineage trigger, refund aggregate serialization, Rewardful API/webhook compatibility, or Production schema compatibility. CI success must not be interpreted as release approval.

## Next implementation sequence

1. Add tenant-lineage constraints/trigger using the eventual reviewed workspace-aware click schema.
2. Add serialized adjustment aggregation and refund/reversal invariants.
3. Add transactional RPC with provider event receipt idempotency and concurrency tests.
4. Only then implement Deno HMAC adapter tests against official and merchant-supplied fixtures.
5. Keep Production cutover blocked until migration provenance is restored and isolated staging is genuinely available.
