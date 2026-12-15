# ACAT 3A.82 — Continuous Federated Paper/Shadow Runtime

## Objective

Compose the 3A.81 public market-event integrity gate with the 3A.79 strategy evaluator so every Q-Branch consumes the same verified event window and produces a reviewable Paper result. This is a deterministic window runner and integration contract, not a deployed always-on process.

## Execution path

Public market event window → 3A.81 sequence/heartbeat/buffer validation → exact event-window identity binding → 3A.79 competing strategy evaluation → independent spread and per-branch loss ceilings → immutable digests → human review.

## Controls

- The market stream must be review-ready; gaps, stale evidence, incomplete backfill or malformed events block the run.
- Paper input must match venue, symbol, source, event IDs, sequence, event-time, capture-time and payload digests exactly.
- The stream and Paper reports are digest-checked before composition.
- Every strategy receives the same event window and shared fee/quantity assumptions.
- Spread and per-branch net-loss ceilings are explicit input limits. A breach holds the run.
- Both Q-Branches remain visible; there is no automatic winner, promotion or parameter tuning.
- Reports are deterministic and preserve upstream report digests.

## What is implemented

Offline composite evaluator, JSON schema, synthetic fixture, adversarial tests and CI workflow. It composes existing 3A.79 and 3A.81 evaluators without changing their contracts.

## What is not implemented

No persistent WebSocket client, polling daemon, exchange account connection, credentials, live market subscription, database/event-bus write, strategy deployment, portfolio mutation or real order API. The term "continuous" describes the composable repeated-window runtime contract, not a process running continuously in production.

## Authority

Paper/Shadow only. Live remains disabled and isolated behind the 3A.80 authorization barrier, independent risk control, human approval and a separately implemented execution gateway.
