# ACAT 3A.84 — Isolated Testnet Adapter Contract & Conformance Harness

## Objective
Define a provider adapter boundary that can later be connected to an exchange sandbox without allowing production authority to leak into the Paper/Shadow system.

## Contract
- Environment is exactly \`testnet\`; live and real-execution flags are rejected.
- Endpoint scheme is HTTPS and host must match an explicit sandbox allowlist.
- Only place/cancel/query order operations are modeled. Withdrawal scopes are forbidden.
- Credential references are environment-variable names only. The evaluator never reads environment variables or secret values.
- Transport is \`injected_mock\` in this stage. No HTTP client, socket, DNS, signing request, or external network call exists.
- Every operation has a client order ID and idempotency key. Identical replays are ignored; conflicting payloads for the same key are quarantined.
- Synthetic exchange lifecycle events are normalized and digested for review.

## Federation
Market Data Satellite -> Strategy/Paper Satellite -> Verification Satellite -> Risk Satellite -> Testnet Adapter Contract -> Reconciliation -> Human Review.

The adapter must consume evidence references and policy digests from 3A.77–3A.83. It may not invent missing market evidence or bypass Risk. Reconciliation results return as evidence envelopes, not as trusted truth.

## Explicit non-capabilities
No API keys are read; no testnet endpoint is contacted; no testnet or live order is submitted; no account state is read; no capital or portfolio is changed; no production deployment or strategy promotion occurs.

## Next promotion gate
A separately reviewed implementation may introduce a dedicated testnet-only transport after sandbox credentials and endpoint configuration are explicitly supplied and approved. It must have request signing tests, clock-skew protection, rate-limit handling, durable idempotency, cancel/partial-fill race reconciliation, secret redaction, endpoint pinning and an independently controlled kill switch. Live credentials must never be accepted by this adapter.

## Controlled cognitive evolution
ACAT's cognitive collaborator improves versioned procedures, code, tests, schemas and documentation through reproducible experiments. Q-Branches compare alternative adapters against identical fixtures and adversarial tests. Promotion requires evidence, non-regression and human review. This is verified artifact transfer—not model-weight copying, self-awareness, or autonomous authority.
