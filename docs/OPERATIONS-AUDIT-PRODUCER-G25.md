# G25 — Operations audit producer contract (review-only)

Scope: `tasks`, `activities`, `delivery_projects`. PostgreSQL 17 disposable contract only; no live trigger or migration.

## Event allowlist
- `task.created` / `task.updated`: entity reference and status transition only.
- `activity.created` / `activity.updated`: entity reference only. Subject and details are free-form and never copied.
- `delivery_project.created` / `delivery_project.updated`: entity reference and status transition only.

The workspace and actor are derived from the persisted source row and authenticated context. Workspace reassignment is rejected. Parent account/opportunity references use composite workspace FKs.

## Redaction and atomicity
Task title/description, assignee, priority, due date, activity subject/details, contact data, project name/notes/dates/owner, and raw row snapshots are excluded. A task/project edit that does not change status is represented as a generic redacted update. No-op writes emit no event. Audit failure aborts the source transaction.

## Security
Audit reads require active membership. Browser roles have no audit write privileges. Producer functions require SECURITY DEFINER and fixed empty search_path; actual owner/BYPASSRLS and FORCE RLS must be verified in staging. This fixture does not prove live Supabase configuration.

## Release gates
- Verify actual table columns, constraints, RLS, trigger owner and role grants in isolated staging.
- Add failure-injection and fresh-transaction revocation tests before attaching live triggers.
- Preserve existing DELETE policies; this contract does not grant DELETE.
- No Production schema, backfill, secrets, feature flags or deployment changes.
