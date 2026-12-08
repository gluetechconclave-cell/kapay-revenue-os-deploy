# G61 — Cross-product user behavior and workflow standards

## Product behavior principles

1. **Least privilege:** hide and reject actions the current actor cannot perform; UI checks are convenience, database/API checks are authoritative.
2. **Explicit context:** show the active workspace and direction when they affect the operation. Never silently change scope.
3. **Safe defaults:** new records inherit scope only from a trusted server-validated parent or an explicit permitted selection.
4. **Reversible by design:** prefer draft, archive, disable and revoke workflows over destructive deletion for business records.
5. **Explainable automation:** every automation exposes trigger, action, affected records, status, timestamp, retry state and reason.
6. **Human approval for high impact:** payouts, financial posting, access changes, bulk imports, external messages, provider configuration and production releases require approval.
7. **No silent failure:** show a safe, actionable error with correlation ID; never display raw database/provider errors or secrets.
8. **Data minimization:** fetch explicit projections, mask sensitive values and keep private finance data out of shared reports.
9. **Idempotency:** retrying a request must not create duplicate business effects.
10. **Auditability:** record actor, action, target, scope, outcome, reason and correlation ID; do not log credentials or unnecessary personal data.

## Standard user journey

`Authenticate → resolve memberships → select workspace → select direction (when required) → view scoped dashboard → perform authorized action → validate → confirm high-impact action → persist → audit → refresh only affected queries`.

On logout, account switch or workspace change:
- cancel in-flight queries;
- clear all user/tenant-scoped cached data;
- reset selected direction and transient forms;
- re-resolve memberships;
- fail closed if membership cannot be verified.

## Standard entity lifecycle

Use a shared lifecycle vocabulary where domain semantics allow it:
- `draft` — incomplete, private to authorized editors;
- `active` — available for normal workflow;
- `paused` — temporarily excluded from new automated work;
- `archived` — read-only historical record;
- `revoked` — permission or authorization withdrawn; retain audit evidence;
- `deleted` — only for legally permitted, non-ledger data with explicit retention rules.

Do not force this vocabulary onto provider or finance state machines where domain-specific states are required. Never rewrite historical ledger events to represent a correction; append compensating evidence.

## Interaction patterns

- **Create:** validate required fields and scope before submit; show resulting record and next permitted action.
- **Edit:** show current scope; prevent changing owner/workspace/direction through ordinary edit forms.
- **Delete/archive:** explain impact and linked records; require confirmation for destructive action; prefer archive.
- **Bulk action:** preview exact record count and scope, provide dry-run, then require explicit confirmation and idempotency token.
- **Import:** stage → parse → validate → deduplicate → preview → approve → commit; rejected rows remain downloadable without exposing secrets.
- **Automation:** draft → test/simulate → approve → enable → monitor → pause/revoke; no external side effects in test mode.
- **Financial action:** calculate → show immutable terms/source evidence → maker approval → checker approval → provider execution (only if separately authorized) → reconcile; no automatic money movement.
- **External communication:** preview recipients/content/channel → explicit approval → send → record provider receipt; retries use idempotency keys.
- **Access management:** invite → accept → activate membership → audit; revocation immediately invalidates cached access and active sessions where supported.

## Dashboard and reporting behavior

- Always label date range, timezone, currency, attribution model and data freshness.
- Distinguish actual, estimated, forecast, synthetic/demo and manually entered values.
- Do not combine incompatible currencies or attribution windows without explicit conversion/method metadata.
- Use aggregate reporting for roles that do not need raw personal/financial records.
- Empty, loading, stale, partial and error states must be visually distinct.
- Never turn missing data into zero without an explicit rule.

## Automation safety tiers

| Tier | Examples | Default |
|---|---|---|
| 0 — Read-only | reports, catalog sync, anomaly detection | may run automatically |
| 1 — Reversible internal | draft creation, tagging, reminders | automatic with audit |
| 2 — Internal consequential | bulk edits, assignment, workflow transitions | dry-run + approval |
| 3 — External or financial | email/message send, provider callback changes, payouts, financial posting | explicit human approval |
| 4 — Infrastructure critical | production deploy, DNS, auth/RLS, secrets, destructive migration | explicit approval and rollback plan |

## Stable cross-module patterns

- One shared permission vocabulary; do not create module-specific bypass roles.
- One query-key convention: resource + authenticated user + workspace + direction + filters.
- One error envelope: safe message + stable error code + correlation ID.
- One audit envelope: actor + action + entity + scope + outcome + timestamp + reason.
- One status transition guard per state machine; reject invalid transitions server-side.
- One explicit projection allowlist per API read model.
- One retry policy with bounded attempts, backoff, dead-letter/manual review path and idempotency.
- One feature-flag rule: flags can hide functionality but never grant access.
- One consent and retention policy for analytics, tracking and communications.

## Five-direction configuration

The product supports five configurable directions, but their names and exact responsibilities are not yet confirmed. Therefore:
- keep IDs/codes/names in the direction catalogue;
- avoid hard-coded labels and route branches tied to assumed names;
- use capability-based module registration;
- keep direction-specific workflows in configuration or adapters;
- require an owner-approved mapping before introducing direction-specific automation.
