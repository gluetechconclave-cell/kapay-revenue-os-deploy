# ACAT 3A.86 — Paper Portfolio Ledger & Accounting

## Purpose

A deterministic offline portfolio reducer built on the 3A.84 journal/checkpoint contract and 3A.85 storage-port snapshot. It consumes only events that pass full replay and checkpoint verification; fills detached from the verified journal are not accepted.

## Accounting model

- Decimal strings are parsed with Ruby BigDecimal; binary floating-point is not used.
- Opening balances are explicit and non-negative.
- Only paper_fill journal payloads affect balances and positions.
- Fill identity is idempotent; same ID/same content is counted once, same ID/different content is quarantined.
- Buy/sell accounting uses weighted-average cost.
- Fees are recorded by asset. Base-asset and quote-asset fees are applied directly; third-asset fee conversion is rejected rather than guessed.
- Realized PnL is reported by quote asset, net of fees charged in base or quote currency.
- Unrealized PnL remains null until verified mark-price evidence and a valuation policy are supplied.

## Evidence and failure policy

- Storage snapshot events must exactly match replay input.
- The supplied checkpoint must verify against a full deterministic journal replay.
- Invalid fields, asset identity changes, insufficient balances/positions, duplicate-ID collisions, or unsupported fee semantics fail closed.
- Report digest is an integrity checksum, not a signature or proof of trusted durable storage.

## Authority boundary

Offline reducer only. No exchange/account connection, credential access, order creation/cancellation, persistent portfolio/database write, funds movement or Live activation. The 3A.85 in-memory adapter is not durable and does not prove cross-process transaction semantics. Supabase remains excluded from trading persistence until RLS/tenant isolation and negative cross-tenant tests pass. Existing D1 admin storage is not a trading ledger.

## Required next evidence

1. Durable provider transaction and uniqueness semantics.
2. Cross-process concurrency and crash/restart recovery.
3. Backup/restore and retention verification.
4. Tenant-isolation negative tests and audited access controls.
5. Verified mark-price evidence for unrealized PnL.
6. Independent reconciliation and human review before Testnet promotion.

Live execution remains separately gated and disabled.
