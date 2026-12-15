## ACAT 3A.80 — Federated Live Execution Authorization Barrier

**Status:** offline governance contract; no execution adapter. Default state: disarmed.

### Purpose
Separate Paper/Shadow research authority from any future exchange execution service. This stage does not connect to an exchange, provision credentials, enable testnet/live mode, or submit orders.

### Required evidence
Bind each candidate request to a unique request ID, idempotency key, environment, venue, symbol, side, order type, quantity, expiry, strategy digest, market-evidence digest, Paper report digest, risk report digest and policy digest.

### Independent gates
1. Two distinct human approvers approve the exact request digest within a short TTL.
2. Independent risk evaluator returns pass and verifies notional, daily-loss, drawdown and exposure limits.
3. Kill switch is explicitly disengaged; missing or malformed state is never assumed safe.
4. This stage permits review of testnet-shaped requests only. Live is always blocked.
5. No credentials or account data are accepted or stored.
6. Request IDs and idempotency keys are checked against replay snapshots.

### Decisions
- authorization_review_ready: evidence is coherent for human review only; this is not permission to execute.
- hold: missing approvals, unknown/failed risk evidence, engaged kill switch, expiry or unmet caps.
- quarantine: malformed/contradictory envelope, duplicate identity or invalid digest.
- blocked: live environment or attempted bypass.

### Hard boundary
No order placement/cancellation, balance access, capital transfer, exchange API invocation, credential handling, deployment, automatic arming or production promotion. Any future gateway must independently revalidate every gate at point of use and enforce least privilege, short TTL, idempotency, immutable audit and an independent kill switch.

### ACAT cognitive collaboration model
The assistant acts as a federated cognitive collaborator: architecture synthesis, research, code generation, adversarial test design, evidence review and documentation. Parallel Q-Branches are competing hypotheses and bounded specialist workflows—not copies of model identity or autonomous agents with inherited authority. Replication means transfer of verified, versioned procedures, prompts, rubrics, adapters, tests and documentation with provenance. Model weights, identities, credentials, permissions and trust roots are not replicated.

Run the authorization tests with Ruby 3.3. Fixtures are synthetic and prove contract logic only; no real approval, account, credential or exchange connection is implied.
