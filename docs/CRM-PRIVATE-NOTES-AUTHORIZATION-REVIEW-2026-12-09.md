# Private CRM notes authorization review — 2026-12-09

## Scope
Read-only review of `docs/sql/ACCOUNT-PRIVATE-NOTES-TENANT-DRAFT.sql`,
`tests/account-private-notes-tenant-contract.sql`, the CRM tenant RLS draft,
and the contact/account React data contracts at commit
`fd58a33568621cd48608509315e8caa67c9e4288`.

No Production resources, schema, data, grants, policies, Auth settings, secrets,
or deployments were changed.

## Findings

### 1. Account private-notes authorization currently checks workspace membership only

The draft helper `private.can_view_account_private_notes(workspace_id)`
requires an active workspace membership and one of owner/admin/manager/operator.
It does not check the existing direction-membership predicates
`private.has_direction_access(direction_id)` or
`private.can_edit_direction(direction_id)`.

The current target architecture requires workspace and direction gates to
intersect for direction-scoped CRM data. The parent account therefore needs a
verified direction ownership/access contract before private-note access can
be approved. Do not infer a direction from a client-supplied value.

**Required change before approval:** bind the note to a trusted parent account
and enforce both workspace membership and the account's verified direction
access. Write permissions must apply the direction editor predicate as well.
The exact behavior for accounts shared by multiple directions must be decided
rather than guessed.

### 2. Contract tests do not yet model direction isolation

The current private-notes contract tests owner/analyst/finance-viewer/suspended
and cross-workspace behavior. They do not create direction memberships, model
accounts associated with directions, or assert that workspace membership
without direction membership is denied.

**Required tests:** workspace-only member denied; direction-only member denied;
workspace operator without direction membership denied; valid member with both
gates allowed; cross-direction parent access denied; and no client-forged
workspace/direction binding.

### 3. No protected contact-notes design exists

The reviewed draft and contract cover `account_private_notes` only.
`contacts.notes` is removed from the general React SELECT projection,
form, and `ContactInput` type, but this is application-layer minimization.
There is no reviewed `contact_private_notes` relation, access helper, retention
policy, or isolated RLS contract.

**Required design:** decide whether contact notes inherit the contact's
workspace and direction access or require a stricter PII-specific capability.
Keep notes out of general contact projections and writes until the protected
relation and database policy tests exist.

### 4. Backfill draft is non-destructive but not yet a complete cutover plan

The account draft copies non-NULL legacy notes and verifies exact text equality,
workspace equality, counts, and the composite parent FK. It deliberately does
not clear `accounts.notes`, which is correct for this review stage.

Before any future cutover, add a reproducible backup/checksum manifest and
explicitly verify the restoration procedure. Clearing legacy fields must remain
a separate, separately approved operation. No legacy column should be dropped
until every consumer and rollback path is accounted for.

## Decision

**NO-GO for private-notes rollout.** The existing account draft is a useful
workspace-only prototype, not yet compliant with the current workspace AND
direction authorization model. Contact private notes are not designed yet.

## Safe next steps

1. Establish account-to-direction ownership semantics from existing trusted
   relationships; surface ambiguous/multi-direction accounts for review.
2. Revise the isolated account-private-notes helper and tests to enforce
   workspace AND direction access.
3. Design the contact-private-notes relation and role matrix separately.
4. Inventory all consumers of both legacy notes columns before migration.
5. Run contracts in disposable PostgreSQL and an isolated Supabase Preview
   only after migration provenance is repaired.
6. Keep all SQL review-only and obtain explicit approval before Production DDL,
   backfill, legacy clearing, or deployment.
