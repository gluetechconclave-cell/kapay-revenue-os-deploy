# ACAT 3A.68 — Paper Trading & Live Trading Integration Architecture

**Priority:** P0 strategic integration domain  
**Parent:** ACAT 3A.67 Authentic Autonomous Automation & Credential Governance  
**Status:** architecture and connector-capability inventory; no trading account authenticated, no order execution enabled  
**Operating rule:** research and paper simulation may be automated within bounded quotas; live capital movement remains a separately authorized capability.

## 1. Mission

Make market intelligence, strategy research, paper execution, and eventual live execution work as one evidence-driven trading subsystem within ACAT — without conflating data access, backtesting, simulated fills, exchange connectivity, and real-money order authority.

The objective is not to maximize trade frequency. It is to maximize the quality, traceability, reproducibility, and risk-adjusted reliability of decisions while preserving capital controls and a verifiable stop mechanism.

## 2. Literal capability inventory

The connected assistant tool catalog currently exposes the following capabilities. These are verified tool-surface observations, not proof that the same providers are integrated into the KAPAY/ACAT application runtime.

| Satellite | Observed capability | Boundary |
|---|---|---|
| Binance connector | Read-only spot/futures prices, candles, order books, trades, funding, open interest, exchange metadata and positioning endpoints | No order-placement, cancellation, account-balance or withdrawal tool was found in the currently exposed tool catalog |
| TraderSpy | Crypto prices/candles, technical indicators, derivatives, market screening, signal feed, signal outcomes, trader/position analytics | Signals and tracked trader positions are observations, not an execution mandate or verified copy-trading authorization |
| CoinMarketCap | Quotes, technical analysis, derivatives/global metrics and deep-research reports | Market-data/research plane only; CMC API key is not an exchange credential |
| Trader AI | Strategy DSL, validation, historical backtests, result analysis, optimization and a public AI Trader live leaderboard | Historical backtest is not forward paper trading. Leaderboard bots trade on their own real-money accounts; the connector does not grant control over the user's exchange account |
| Hyperliquid PnL Auditor | Read-only account snapshot/history/recent activity for a public wallet address | Audit-only; no private key, signing, order placement, withdrawal or account mutation |
| GitHub / Cloudflare / Supabase | Source, CI, preview/runtime candidates and persistent data infrastructure | Existing systems can host reviewed components, but no trading service, order router or live trading runtime is proven deployed |

**Hard distinction:** a live market-data feed is not Live Trading. A public leaderboard showing another bot's real-money performance is not the user's Live Trading. A historical backtest is not Paper Trading. A Paper Trading engine is not an exchange sandbox, and neither is production execution.

## 3. Target architecture — separated planes

```text
                 ACAT TRADING CONTROL PLANE
          Policy Guardian · Registry · Risk Authority
                           |
            Research / Signal Normalization
                           |
        +------------------+------------------+
        |                  |                  |
   Market Data         Strategy Lab       Portfolio Audit
 Binance / TraderSpy   Trader AI / CMC    Hyperliquid (read-only)
        |                  |                  |
        +---------- Canonical Market Events --+
                           |
                Strategy Decision Contract
                           |
                  Risk Pre-Trade Gate
                           |
              +------------+------------+
              |                         |
        PAPER EXECUTION             LIVE EXECUTION
        simulated ledger            disabled by default
        deterministic fills         separate signer boundary
        fees/slippage model          explicit approval gate
        no exchange orders           exchange-specific adapter
              |                         |
        Paper Portfolio             Exchange Account
              |                         |
        Reconciliation / Metrics / Audit / Kill Switch
```

### 3.1 Market-data plane

- Provider adapters normalize symbol, venue, product type, quote currency, event time, receive time, interval, finality, source and freshness.
- Preserve original provider payload references/digests and normalized values separately.
- Detect stale, missing, out-of-order, duplicated and conflicting observations.
- Never silently merge spot, USDⓈ-M, COIN-M, options, DEX and Hyperliquid instruments as if they were identical.
- Track source coverage and rate-limit budgets; no paid fallback without explicit approval.

### 3.2 Strategy research plane

- Store strategy definitions as versioned, deterministic artifacts with explicit market, timeframe, inputs, parameters, warm-up, entry/exit rules and risk settings.
- Require reproducible backtest configuration: dates, symbol, timeframe, starting balance, leverage, fees, spread, slippage, data source and engine version.
- Separate in-sample, out-of-sample and walk-forward evidence; record sample size, trade count, drawdown, expectancy, profit factor, Sharpe, exposure and rejected trades.
- Treat optimization as hypothesis generation. No optimized parameter set becomes active without an independent validation run and review.
- Include regime segmentation, survivorship/data-quality warnings and sensitivity to fees/slippage.

### 3.3 Paper execution plane

Paper mode is the first execution target. It must be independent of live credentials and must not have any route to a real exchange order endpoint.

Required capabilities:
- virtual cash, positions, realized/unrealized PnL, fees, funding, borrow/margin and equity ledger;
- deterministic order lifecycle: proposed → risk_checked → accepted → working → partially_filled → filled / cancelled / rejected / expired;
- fill simulation based on timestamped bid/ask, depth and trade prints where available; configurable conservative slippage and partial-fill assumptions;
- maker/taker fees, funding payments, spread, latency and market-impact assumptions;
- idempotent order and event IDs; immutable ledger entries; replayable event stream;
- mark-to-market and reconciliation against source prices;
- strategy-level and portfolio-level performance reports;
- explicit distinction between simulated fill, exchange testnet fill and real fill.

Backtest and forward paper are separate test stages. A backtest consumes historical bars; forward paper consumes time-ordered live market observations and simulates decisions/fills without sending orders.

### 3.4 Live execution plane

Live execution is a separately deployed, disabled-by-default adapter. It is not activated by enabling a data API key.

Mandatory controls before any live order:
1. Owner explicitly authorizes the exact exchange, account/subaccount, symbols, products, strategies, order types, maximum notional, leverage ceiling, daily loss limit and activation window.
2. Dedicated exchange API key is created with trading permission only; withdrawals and transfers disabled; IP allowlist enabled where supported.
3. Separate secret store and runtime identity; never share keys between paper, testnet and live.
4. Pre-trade risk service independently validates every order, including reduce-only/close orders.
5. Per-order and aggregate notional caps, maximum open positions, maximum leverage, maximum daily loss, maximum drawdown and exposure concentration limits are enforced server-side.
6. Kill switch blocks new risk immediately and supports cancel-open-orders / reduce-only close policy only when separately configured and authorized.
7. Idempotency, client order IDs, duplicate-submit protection, reconciliation and alerting are mandatory.
8. Withdrawals, transfers, subaccount movement, collateral changes and permission changes remain permanently outside the trading adapter's capability set.

No credential, order router, signer, or live execution service is provisioned by this document.

## 4. Canonical strategy and order contracts

### Strategy decision
- `decision_id`, `strategy_id`, `strategy_version`, `market`, `venue`, `instrument_type`, `symbol`
- `timeframe`, `data_as_of`, `signal_time`, `side`, `intent`
- `entry_condition`, `invalidation_condition`, `stop_condition`, `target_condition`
- `confidence` (calibrated, with provenance; never used alone as a sizing rule)
- `evidence_refs[]`, `risk_profile_id`, `expiry`

### Order intent
- `order_intent_id`, `decision_id`, `execution_mode` (`paper` | `testnet` | `live`)
- `account_ref`, `venue`, `instrument`, `side`, `order_type`, `time_in_force`
- `quantity`, `limit_price`, `reduce_only`, `client_order_id`
- `risk_check_id`, `approval_ref`, `idempotency_key`, `expires_at`

The mode is immutable for an order intent. A paper intent cannot be upgraded or replayed into live mode. Live order intents require a distinct signed authorization artifact and a second risk evaluation.

## 5. Risk policy and kill-switch hierarchy

Risk gates are evaluated in this order:
1. provider/source health and data freshness;
2. instrument allowlist and trading status;
3. strategy/version allowlist;
4. account, venue and mode allowlist;
5. order schema, tick/lot/notional constraints;
6. current exposure, margin and concentration;
7. per-order, daily and portfolio loss limits;
8. slippage/spread/market-depth guard;
9. duplicate/idempotency and order-expiry checks;
10. approval and runtime authority check.

Any unknown critical input, stale price, missing stop policy, inconsistent account state, failed reconciliation or risk-service outage results in **fail closed**: reject new exposure and alert. The kill switch must be independent of strategy logic and remain available when a strategy worker is faulted.

Risk controls must include hard caps and must not be dynamically relaxed by an AI agent. A strategy may propose tighter limits; only the owner may approve higher limits.

## 6. Evidence and performance standards

Every simulated or real order must be traceable to:
- exact strategy and version;
- input data source, timestamps and freshness;
- signal/decision record;
- pre-trade risk evaluation;
- mode and account identity;
- order lifecycle and fills;
- fees, funding and slippage;
- post-trade reconciliation;
- audit correlation ID.

Performance reporting must show gross and net PnL separately, realized and unrealized PnL separately, max drawdown, exposure, turnover, trade count, win/loss distribution, average win/loss, expectancy, fees/funding, slippage, rejected orders, missing-data intervals and confidence/coverage caveats.

Never rank strategies by return alone. Compare drawdown, sample size, regime, costs and out-of-sample stability. Public leaderboard returns are not independently comparable without matching risk and execution assumptions.

## 7. ACAT provider collaboration and routing

- **Binance:** primary exchange-market data adapter candidate; separate future testnet/live order adapters only after capability and account review.
- **TraderSpy:** signal/technical/derivatives and tracked smart-money evidence satellite; never auto-copy a signal directly into an order.
- **CoinMarketCap:** cross-market context, asset identity, research and independent data validation.
- **Trader AI:** strategy DSL, backtest, optimization and external live-bot observation; do not treat its leaderboard bots as owned agents.
- **Hyperliquid PnL Auditor:** read-only portfolio reconciliation and audit, using public address only.
- **GitHub:** versioned strategy specs, risk policies, tests, decision records and release approvals.
- **Cloudflare Workers:** candidate market-data ingestion / stateless adapter surface only after runtime and binding review; no secret is placed in Pages/browser code.
- **Supabase:** candidate system of record for strategy versions, paper ledger, orders, fills, risk decisions and audit events; schema/RLS migrations require separate review and approval.
- **PostHog:** aggregate product/operations analytics only; never send keys, signed payloads, raw account identifiers or sensitive order details.
- **Context7:** documentation retrieval for current provider API contracts; source documentation version/date stored with adapter evidence.

Provider-neutral routing must use declared capabilities, not brand preference. If two sources conflict, preserve both observations, apply source-quality policy and mark the decision as conflicted rather than silently selecting the more convenient value.

## 8. Phased implementation plan

| Stage | Deliverable | Exit gate |
|---|---|---|
| T0 — Inventory | Exact connected tool/runtime capabilities, instrument map, provider limits and current project blockers | Evidence-backed registry; no assumed connectivity |
| T1 — Research | Canonical market events, source quality, signal normalization, strategy DSL and deterministic backtest contract | Reproducible tests and documented coverage |
| T2 — Paper MVP | Forward paper ledger, fill simulator, fees/funding/slippage, risk engine, kill switch, replay | No network path to real order APIs; deterministic replay and adversarial tests pass |
| T3 — Exchange testnet | Isolated testnet adapter and reconciliation | Separate credentials, testnet-only host allowlist, negative tests prove live host unreachable |
| T4 — Live readiness | Threat model, account scope, risk limits, operational runbook, incident response, monitoring | Explicit owner sign-off and independent security review |
| T5 — Limited live pilot | Strictly capped allowlisted strategy/account and time window | Continuous reconciliation, kill-switch drill, rollback/disable test and owner approval |

No stage is considered complete because a document or secret name exists. Each exit gate requires exact evidence, test results and a timestamp.

## 9. Current implementation reality and blockers

As of this architecture change:
- Connected assistant tools provide extensive read-only crypto market data and analytics.
- Trader AI exposes historical backtesting and a public leaderboard of third-party real-money bots; it does not provide a user-owned exchange execution capability through the observed connector methods.
- The exposed Binance connector catalog contains market-data methods; no order-placement or withdrawal method was found.
- Hyperliquid auditor methods are read-only and operate on public addresses.
- A project-native forward paper trading ledger/engine has not been verified as deployed.
- No exchange account key, testnet key, live trading key, order router, signer, trading database schema or live trading deployment has been verified.
- Existing ACAT/KAPAY Supabase RLS and tenant-isolation findings remain blockers for any multi-tenant trading ledger or account data plane.
- Existing Cloudflare Workers preview build issue and Supabase Preview skip remain separate delivery blockers; this stage does not modify those configurations.

Therefore the current status is **research integrations available; paper engine not yet implemented/verified; live execution disabled and not ready**.

## 10. Security, cost and governance constraints

- Default to read-only market data and free-tier capabilities; no paid APIs, data subscriptions, premium backtests or plan upgrades without explicit approval.
- No credentials in source, docs, fixtures, CI output, logs, analytics or assistant messages.
- Paper, testnet and live credentials must be different identities and secret stores.
- Never enable withdrawal or transfer permissions for trading automation.
- Do not infer a trading API from a market-data API token.
- Do not infer that a provider connector available to ChatGPT is available to the deployed app.
- Do not activate copy trading, strategy publishing, exchange linking or real-money bots on the user's behalf.
- Any live-trading action is a financial action and requires an explicit, scoped approval at the point of activation.

## 11. 3A evolution / Q-Branch rule

Parallel candidate branches may compare:
- fill models and latency assumptions;
- data normalization and provider quality scoring;
- risk-policy implementations;
- strategy evaluation metrics;
- paper ledger schemas and event contracts.

Use identical datasets, fees, slippage, latency and test cases. Reject candidates that improve headline return by weakening risk controls, leaking credentials, hiding drawdown, omitting costs or changing the evaluation sample. Replicate only reviewed code, schemas, tests and documentation — never account identities, secrets, private keys, trust roots or production authority.

## 12. Explicit decision

3A.68 makes Paper Trading the first execution milestone and Live Trading a controlled future capability. The current state is not live-trading-enabled. This is the truthful boundary until a paper engine, testnet adapter, risk gates and separately authorized live exchange integration are independently demonstrated.
