# G41 — Canonical commission terms calculation and resolver contract

**Status:** disposable PostgreSQL contract only. Not a migration and not deployed.

## Implemented in the contract

- One canonical version model with workspace/program/optional-offer scope.
- Parent composite foreign keys; separate partial unique indexes for program and offer version/effective-time scopes.
- Evidence digest required for approved rows; independent reviewer and approval timestamp; immutable approved versions.
- Append-only revocation relation.
- Exact-scope event-time resolver; future effective versions; no implicit offer-to-program fallback; revoked latest version returns no terms rather than falling back.
- Calculation v1: fixed per qualified event; percentage of sale amount; matching currency; minimum basis threshold; maximum commission cap; half-up precision; explicit adjustment policy.
- Synthetic two-workspace fixtures and cross-workspace FK rejection.

## Contract coverage

`tests/finance-commission-terms-g41-contract.sql` validates:
1. Percentage threshold, percentage calculation and cap.
2. Fixed qualified-event calculation and half-up rounding.
3. Currency mismatch rejection.
4. Future-effective version boundary.
5. Exact offer scope and no program-level fallback.
6. Revoked-latest no-fallback behavior.
7. Cross-workspace program FK rejection.
8. Approved-version and revocation immutability.

## Explicit limitations / next hardening

This is a behavioral contract, not a production-ready SQL package. It intentionally isolates the model under `finance_g41` and does not assume the live tenant schema exists. The next iteration must add private SECURITY DEFINER RPCs, trusted capability checks for maker-checker approval, RLS + FORCE RLS, table/function grants, concurrency serialization for approval races, and immutable calculation snapshots linked to G34. The contract does not prove hosted Supabase Auth/PostgREST behavior.

No live database, payout, commission ledger, secrets, provider or deployment was changed.
