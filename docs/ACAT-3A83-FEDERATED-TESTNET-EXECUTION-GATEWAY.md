# ACAT 3A.83 — Federated Testnet Execution Gateway & Order Lifecycle Reconciliation

## Purpose
Bridge verified market evidence and Paper/Shadow research to an isolated, reviewable execution contract. This stage defines an offline mock/sandbox evaluator; it does not connect to an exchange or place testnet/live orders.

## Federated flow
1. Market Data Satellite supplies normalized, sequence-checked public market evidence (3A.77–3A.81).
2. Strategy/Q-Branch Satellite emits an order intent tied to the same evidence window (3A.79–3A.82).
3. Verification Satellite checks provenance, freshness, event identity and deterministic digests.
4. Risk Satellite independently applies notional, session-loss, expiry and kill-switch constraints.
5. Execution Gateway accepts only `testnet` plus an allowlisted `mock` or `sandbox` adapter.
6. Reconciliation evaluates submit/accept, partial fill, fill, cancel and reject outcomes against client order IDs and requested quantities.
7. Human review receives a deterministic, digest-bound report. No automatic promotion follows.

## Safety invariants
- `live` and `real_execution` flags are hard rejected; environment must equal `testnet`.
- No API keys, secrets, account identifiers, withdrawal scopes or real exchange endpoints are accepted.
- Client order IDs are unique within a request; fills cannot exceed requested quantity.
- Tick size, step size, minimum notional, per-order notional, session loss, expiry and kill switch are validated.
- Unknown or malformed evidence is quarantined; breached risk limits are held.
- The evaluator is deterministic and offline. Its output is not an exchange acknowledgement, execution permission or proof of a real testnet fill.

## Order lifecycle model
`intent → accepted → partially_filled → filled` with alternative terminal outcomes `cancelled` and `rejected`. This evaluator reconciles supplied synthetic fill events; it does not perform network I/O, model queue priority, guarantee fills, or handle exchange-specific races. A future adapter must implement idempotent submit/cancel, durable event journaling, exchange sequence reconciliation and explicit sandbox endpoint allowlisting.

## Cross-satellite evidence contract
Every future dispatched intent must bind: strategy/version, source event window, market snapshot digest, risk report digest, policy version, client order ID, environment, expiry and correlation ID. Independent verification must reject mismatched evidence or replayed IDs. Each satellite returns provenance, decision, reasons, timestamps and a canonical report digest.

## Promotion gates
- 3A.83: offline contract and adversarial tests.
- Next: real sandbox/testnet adapter in a separately reviewed PR, using dedicated testnet-only credentials and endpoint allowlists; never reuse live credentials.
- Live pilot: separate governance stage requiring explicit owner approval, independently verified authorization, withdrawal-disabled least-privilege keys, hard capital/notional/loss limits, independent kill switch, staged rollout and emergency rollback. No live execution is enabled by this PR.

## Cognitive collaborator / controlled evolution
ACAT's cognitive collaborator contributes architecture, research, implementation proposals, tests, documentation and evidence-based review. Improvement is applied to versioned artifacts—skills, prompts, procedures, adapters and workflows—through reproducible experiments, independent checks and human-governed promotion. Parallel Q-Branches are competing hypotheses evaluated on identical evidence; “quantum replication” is a project metaphor for parallel exploration and verified skill transfer, not literal model copying, consciousness, credential replication or autonomous authority. The model cannot rewrite its underlying weights or operate persistently between sessions.

## Validation
Run `ruby tests/acat-testnet-execution-gateway-test.rb`. CI runs the same suite on pull requests. This stage does not write to Supabase, Memory, exchange accounts or production services.
