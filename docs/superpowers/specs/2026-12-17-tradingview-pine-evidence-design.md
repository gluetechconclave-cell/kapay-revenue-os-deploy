# ACAT TradingView Pine Evidence — Design

**Date:** 2026-12-17  
**Status:** implementation candidate; read-only, no receiver activation

## Intent

Use Pine Script v6 as an independent, supplementary market-data evidence source for ACAT. Compare a TradingView chart feed with a configurable second venue on the same timeframe, expose discrepancies, and define a deterministic JSON event contract that ACAT can validate later.

## Goals

- Compare confirmed OHLC values and bar timestamps between the chart symbol and one configurable reference symbol.
- Surface missing reference data, timestamp misalignment, invalid OHLC structure, and price divergence in a compact chart status panel.
- Emit a versioned JSON evidence event through TradingView `alert()`, only when the operator explicitly enables alerts.
- Validate the event offline in the existing Ruby test stack.
- Preserve source provenance and clearly label TradingView data as untrusted external evidence.

## Non-goals

- No order, strategy, portfolio, account-stream, wallet, withdrawal, or capital-moving capability.
- No credentials, secrets, HMAC keys, or webhook URLs in Pine source.
- No direct database writes, Cloudflare deployment, TradingView alert creation, or production activation in this stage.
- No claim that a TradingView payload is cryptographically authenticated or a replacement for Binance/OKX canonical feeds.
- No volume equality check: venue volumes can use different units and aggregation semantics.
- No historical backfill through Pine alerts; alert delivery is a forward-only realtime channel.

## Approaches considered

1. **Direct Pine → existing Worker webhook.** Rejected for this stage: the deployed `autonomous-crypto-agi-trader` Worker is currently GET/HEAD-only and has no POST ingestion route; its source is not present in the connected repository. Reusing it without a reviewed source-controlled route would be unsafe.
2. **Pine evidence emitter + schema + offline validator.** Selected: delivers the independent cross-check and stable contract now, with no new infrastructure or live side effects. The receiver can be attached later to a verified existing Worker through a separate reviewed change.
3. **Pine-only visual overlay.** Rejected: it would not define a machine-readable event contract for later ACAT integration.

## Architecture

- Chart symbol is the primary observation; the operator selects a reference symbol from another venue.
- Both sources are sampled from the prior completed bar using `request.security()` with explicit gap handling and lookahead settings. The script emits only after the current chart bar is confirmed, intentionally introducing one chart-bar delay to avoid using an unconfirmed reference bar.
- Price parity is evaluated using maximum absolute OHLC deviation in basis points relative to the primary close. The tolerance is configurable.
- Volume is carried as raw source data but is not compared.
- JSON events include schema/version, deterministic event identity, source identifiers, timeframe, prior bar open/close times, observed time, primary/reference OHLCV, alignment, deviation, result status, and explicit no-execution authority.
- The Ruby validator checks shape, types, finite numeric values, OHLC invariants, timestamp alignment, event identity, and the non-authority boundary.
- Pine alert delivery remains disabled by default. TradingView alerts only become active after an operator creates an alert in TradingView; no webhook URL is embedded.

## Trust and safety

TradingView is an independent corroborating source, not the system of record. Its alert payload is untrusted until a future receiver validates schema, rate, freshness, deduplication, source scope, and ingress controls. Any future receiver may HMAC-stamp accepted bytes for downstream integrity, but that does not authenticate TradingView as the original sender. The evidence must never grant trading or deployment authority.

## Constraints and acceptance

- Pine version: v6.
- No new dependencies or paid services.
- Ruby standard library only for contract tests.
- Static Pine contract checks in CI do not prove TradingView compilation. A successful manual Pine Editor compile and controlled alert test are separate gates.
- Receiver, webhook, database persistence, and live use remain disabled until the relevant Worker source and endpoint are reviewed and approved.
