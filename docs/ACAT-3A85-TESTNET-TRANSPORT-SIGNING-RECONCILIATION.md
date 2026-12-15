# ACAT 3A.85 — Testnet Transport Signing & Order Reconciliation

## Goal
Specify the security-critical boundary that a future isolated testnet transport must satisfy. This stage is a deterministic offline contract and conformance harness, not an enabled transport.

## Request signing contract
- Canonical JSON sorts object keys recursively before signing.
- Signing is delegated to an injected signer interface; no environment variables, files, secret stores, or credentials are read.
- Timestamp skew is bounded (default 5 seconds); receive window is 1–60,000 ms.
- Request identity binds testnet environment, client order ID, and idempotency key.
- Live/real-execution requests are rejected. Signatures are redacted from diagnostics.

## Retry and rate-limit contract
- A 429 response may be retried only with a bounded Retry-After value (0–60 seconds), same idempotency key, and within an explicit attempt limit.
- An ambiguous submit response or 5xx response requires query/reconciliation before any resubmission. Never blindly repeat an order submission.
- Missing idempotency key, exceeded attempts, or malformed retry hints hold or stop the operation.

## Lifecycle reconciliation
- Events are keyed by client order ID and monotonic sequence.
- Exact duplicate event identities are idempotent; conflicting payloads, gaps, out-of-order events, live events, terminal-state regression, or cumulative-fill regression are quarantined.
- Partial fill followed by cancel is reconciled using cumulative executed quantity; cancel acknowledgement does not erase already executed quantity.
- Cancel/fill races remain evidence for review; terminal state is not rewritten by later contradictory events.

## Federation and controls
Market Data -> Paper/Shadow Strategy -> Verification -> Independent Risk -> 3A.83 Gateway -> 3A.84 Adapter Contract -> 3A.85 Signing/Reconciliation -> Human Review.
The evaluator consumes synthetic evidence only. It has no HTTP client, socket, DNS, exchange adapter, order API, account reader, or credential loader.

## Explicit non-capabilities
No endpoint contacted; no key or secret accessed; no testnet/live order submitted or cancelled; no account state read; no capital moved; no production deployment; no automatic promotion.

## Promotion gate
A later, separately approved testnet-only implementation must add transport isolation, endpoint pinning, TLS verification, secret-manager integration with scoped testnet-only credentials, server-time synchronization, durable idempotency, rate-limit observability, kill-switch enforcement, redaction tests and independent reconciliation. Live credentials and withdrawal scopes must be rejected at configuration and runtime boundaries. Any testnet network activation requires explicit user approval and a separately reviewed change.
