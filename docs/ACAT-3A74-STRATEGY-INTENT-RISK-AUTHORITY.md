# ACAT 3A.74 — Strategy Intent & Independent Risk Authority

**Status:** implemented in an isolated draft branch; targeted GitHub Actions validation passed (run 49581293329). No runtime activation.

## Objective

Introduce an independent, deterministic risk decision between a proposed strategy intent and the existing Paper Engine. The stage strengthens automation without giving a strategy process or integration satellite execution authority.

## Architecture

1. Strategy Intent is an explicit proposal envelope containing strategy ID/version, approval reference/state, instrument, side, quantity and idempotency key.
2. Strategy Risk Authority validates the proposal against a versioned policy.
3. Governed Paper Cycle derives current portfolio state by replaying prior events through the 3A.73 ledger.
4. A denied decision prevents invocation of the Paper Engine.
5. An allowed decision can proceed only to the existing paper simulator and portfolio ledger.
6. Live Execution Gateway remains an independent fail-closed boundary.

## Risk policy controls

- Policy must be active; kill switch must be off.
- Instrument and side allowlists.
- Maximum order notional and projected position notional.
- Maximum gross exposure and portfolio exposure percentage.
- Maximum daily loss and peak-to-current drawdown.
- Maximum bid/ask spread and market-observation age.
- Maximum open-position count.
- Deterministic policy and decision digests for evidence correlation.

## Explicit non-capabilities

This stage does not generate alpha signals, select assets, tune a live strategy, access exchange accounts, sign requests, create/cancel orders, transfer funds, or enable Live Trading. It evaluates an already supplied intent in a paper-only path.

The `approval_state=approved` fixture value is not proof of a human signature. A SHA-256 policy digest is an integrity identifier, not an authenticated signature. Daily PnL, peak equity and open-position context are currently supplied as offline context and are not durably attested. Therefore this is not a production autonomous risk service.

## Q-Branch / controlled evolution

Policy candidates may be compared against the same replay datasets, fixture versions, risk policies and benchmark digests. The system records comparative evidence; it does not autonomously promote a candidate. Promotion requires independent review and must not grant execution authority.

## Integration principles

- Market-data satellites are read-only.
- Research and analytics connectors cannot bypass the Risk Authority.
- Paper and Live execution planes remain isolated.
- Every adapter uses explicit contracts, idempotency, provenance, freshness and fail-closed validation.
- Reuse existing GitHub Actions, Binance public market data and portfolio ledger; do not create duplicate infrastructure.
- No new paid service or storage resource is introduced.

## Gates before unattended Paper Trading

1. Authenticated strategy approval and signed policy distribution.
2. Trusted, durable portfolio event history.
3. Risk context derived from that history, not caller-supplied values.
4. Persistent idempotency and restart/replay recovery.
5. Negative tests for stale, conflicting, missing and forged inputs.
6. Owner-reviewed risk policy and explicit activation.

## Gates before Testnet / Live

Testnet requires an explicitly selected exchange and test environment, dedicated credentials stored outside source control, strict permissions and end-to-end reconciliation. Live additionally requires independent Risk and Execution Authorities, hard limits, kill switch, monitoring, incident recovery and explicit owner approval. No funds-transfer or withdrawal permissions are required or allowed.

## Evidence

GitHub Actions results for the exact PR head are the acceptance evidence. A successful branch CI run does not mean Paper Trading is activated in production or Live Trading is enabled.
