# ACAT 3A.86 — Federated Strategy Learning & Adaptive Calibration

## Objective
Compare competing strategy hypotheses on identical, pinned market evidence and produce a deterministic review report. This is an offline evaluator, not a strategy execution or promotion service.

## Evaluation
- Every branch must use the same trade sample IDs and calibration sample IDs from one market-window digest.
- PnL is cost-adjusted: gross PnL less fees, slippage and funding.
- Reports include trade count, net PnL, win rate, profit factor where defined, maximum drawdown, Brier score and expected calibration error.
- Walk-forward folds keep train and holdout sample IDs disjoint. Holdout evidence is reported separately and cannot be silently reused as training evidence.
- Guardrails can hold candidates for insufficient net improvement, excessive drawdown or poor calibration.

## Governance
No majority vote or automatic winner. Results are candidates for independent Risk and human review only. Missing or invalid data is quarantined; no missing denominator is silently converted to zero.

## Federation flow
Read-only Market Data -> Paper/Shadow Runtime -> Q-Branch strategy candidates -> 3A.86 evaluator -> Independent Risk -> Human Review -> separately authorized promotion proposal.
All branches share the exact market-window digest and sample identities.

## Explicit non-capabilities
No market data fetch, exchange/account access, order submission, portfolio write, Memory/DB write, strategy promotion, credentials read, live trading, or production deployment.

## Next gate
A later paper/shadow runtime integration must bind immutable market event IDs, event-window digest, fee/slippage/funding model version and evaluator digest. Testnet execution remains separately isolated and approval-gated. Live execution remains disabled.
