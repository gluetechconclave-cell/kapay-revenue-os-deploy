# ACAT 3A.76 — Execution Orchestrator & Live Authority Boundary

**Status:** implementation in isolated Draft PR; no runtime activation.
**Parent:** 3A.75 Testnet Execution Contract & Reconciliation.
**Purpose:** provide one deterministic routing boundary for Paper, testnet simulation and Live-gate evaluation without granting an adapter execution authority.

## Architecture

Market observations → Strategy Intent → Independent Risk Authority → Execution Orchestrator → mode-specific adapter → reconciliation/evidence.

The orchestrator is a routing and evidence layer, not a strategy generator, risk authority, exchange client or credential broker.

## Mode contract

- `paper`: delegates to the existing Governed Paper Cycle; it does not bypass portfolio replay or Strategy Risk Authority.
- `testnet_simulation`: delegates only to the deterministic 3A.75 simulator. It does not contact a venue.
- `live`: delegates only to the existing Live Execution Gate. The gate remains fail-closed and cannot be overridden by caller-supplied approval booleans or adapter claims.
- Unknown modes, malformed inputs and missing correlation IDs are denied.

Every orchestrated report includes a correlation ID, mode, result, explicit non-live authority flags and deterministic SHA-256 report digest. A digest is an integrity identifier, not a signature or proof of human approval.

## Cross-satellite collaboration

- Market-data providers publish normalized, source-attributed observations; they have no order capability.
- Research/analytics providers publish hypotheses and benchmark evidence; they cannot approve or execute intents.
- Strategy agents produce versioned intents; they cannot call venue APIs directly.
- Risk Authority independently evaluates each intent and portfolio context.
- Execution adapters advertise a narrow capability manifest. Order lifecycle capabilities must be distinct from account transfer/withdrawal capabilities; the latter are excluded.
- Reconciliation consumes venue/simulator events and produces immutable evidence candidates with event lineage and quarantine reasons.
- Observability joins all stages using correlation IDs and stable event identities.
- Q-Branch compares candidate strategies/adapters on identical replay datasets, policy snapshots and benchmarks. It may propose candidates but cannot self-promote, change permissions, access secrets or write production state.

## Autonomy model

Autonomous work is permitted for read-only collection, normalization, validation, simulation, replay, comparison, alerting and draft pull requests. Retry policies must be bounded and idempotent. Stale, conflicting, incomplete or unverifiable inputs fail closed. Any external action must carry an approved intent, policy version, correlation ID and audit evidence.

## Explicit non-goals

No network client, exchange SDK, API key access, signing, order submission/cancellation, balance access, transfer, withdrawal, database write, production deployment or Live activation is added in this stage. Existing Binance market-data access remains read-only.

## Live activation gates

Live remains blocked until all of the following are separately evidenced:
1. Owner selects the venue, account type, market and symbols.
2. Venue-specific testnet adapter passes submit/query/cancel, duplicate-submit, timeout recovery, partial-fill, fee and reconciliation tests.
3. Credentials are stored in a dedicated secret manager with trade-only scope and withdrawals disabled; no secrets in source, chat or logs.
4. Independent Risk Authority uses authenticated policy approval and durably attested portfolio/exposure/drawdown state.
5. Kill switch, notional/position/loss/drawdown/spread/freshness limits and per-symbol allowlists are tested.
6. Failure injection, restart recovery, reconciliation drift detection, monitoring and incident runbooks pass.
7. A separate explicit owner approval authorizes a narrowly scoped Live pilot.

No single approval flag, CI pass, preview deployment or connected read-only API satisfies these gates.

## Infrastructure constraints carried forward

- No duplicate databases, queues, buckets, Workers or KV namespaces.
- Supabase writes remain blocked pending tenant isolation and RLS remediation.
- Existing Cloudflare Worker Preview blocker remains unresolved until authoritative Wrangler source/config is located.
- No paid services or resource creation without explicit approval.
