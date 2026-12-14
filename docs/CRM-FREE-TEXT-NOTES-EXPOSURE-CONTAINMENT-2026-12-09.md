# CRM free-text notes exposure containment — 2026-12-09

## Finding
The application-layer containment for `accounts.notes` did not cover `contacts.notes`. The contacts hook selected the free-text field and the Contacts panel displayed and wrote it. Contact notes may contain sensitive personal context and must not be included in the general contact directory response.

## Change on PR #21
- `react-app/src/features/contacts/useContacts.ts`: removed `notes` from the summary/input types and Supabase SELECT projection.
- `react-app/src/features/contacts/ContactsPanel.tsx`: removed the legacy contact notes editor and stopped submitting the field through the general contacts table.
- `react-app/src/features/contacts/ContactsPanel.test.tsx`: added a regression assertion that a legacy contact-note string is not rendered and the general form has no notes editor.

The earlier account-level containment remains in place. Both general CRM directory surfaces now omit the legacy free-text notes fields.

## Important database limitation
This is UI/query minimization, not a database security boundary. Production still has broad authenticated SELECT policies on `accounts` and `contacts`; direct PostgREST/SQL clients may still read the legacy columns. The private account-notes table exists only as review SQL and is absent in Production. There is no equivalent approved protected contact-notes relation in Production.

Do not claim legacy notes are protected until database grants/RLS or a reviewed secure view/column design actually removes general access. A dedicated contact-private-notes relation requires its own product role matrix and parent/workspace/direction ownership contract.

## Remaining gates
1. Inventory all consumers of both legacy notes columns, including API/RPC, exports, reports, background jobs and SQL views.
2. Design separate protected account and contact notes capabilities, including audit and retention requirements.
3. Rehearse backfill with exact counts, content checksums, parent/workspace consistency and rollback.
4. Only after explicit approval, clear legacy fields in a separate cutover. Do not drop columns while any consumer or restore path remains.
5. Deploy and verify restrictive database authorization before exposing private-note UI.

No Production schema, grants, policies, data or deployment were changed.
