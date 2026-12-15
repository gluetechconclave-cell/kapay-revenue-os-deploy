# ACAT 3A.79 — Federated Paper/Shadow Strategy Runtime

**Status:** offline deterministic Paper/Shadow evaluator. **Authority:** no execution rights.

## Objective
Evaluate competing, predeclared strategy branches against the same pinned and ordered public market-event window. The runtime is deterministic and event-time aware. It prevents a strategy from using future quotes to form its signal.

## Data and sequence contract
Input quotes must be normalized public market events with venue/symbol, source, event ID, strictly increasing consecutive sequence, event and capture timestamps, bid/ask and source digest. Gaps, duplicate identities, crossed books, stale quotes, invalid times or excessive windows cause hold/quarantine; no silent repair. The fixture is synthetic.

## Q-Branch protocol
Two fixed, non-executable research algorithms are included: momentum and mean-reversion. Both receive the identical first two quotes and threshold. Signal is computed only from that prefix; hypothetical entry uses the next quote and hypothetical exit uses the subsequent quote. This separation avoids look-ahead leakage in the sample path. Branches cannot submit code or arbitrary expressions into the evaluator.

## Paper accounting
Long entries cross the ask and exit at the bid; short entries cross the bid and exit at the ask. Gross PnL, entry/exit fees and net PnL are reported per hypothetical round trip. The model is a small top-of-book illustration, not full-depth execution, queue modelling, market impact, or a promise of fills. Fees and quantity are explicit inputs.

## Decisions
- `paper_shadow_report_ready_for_human_review`: valid pinned window and deterministic branch reports.
- `hold`: stale evidence, unresolved sequence gap or insufficient events.
- `quarantine`: malformed, duplicated, crossed, out-of-order or unsupported input.

## Governance
All branches use the same data, fee and quantity assumptions. No automatic winner, deployment, parameter tuning or strategy promotion. Report preserves both branches and their digests. Human review is mandatory.

## Authority boundary
No account stream, credentials, exchange order API, order creation/cancellation, funds transfer, portfolio/Memory/DB writes, risk policy mutation or Live activation. Live execution remains a separate 3A.80 gateway with independent authorization and kill switch.
