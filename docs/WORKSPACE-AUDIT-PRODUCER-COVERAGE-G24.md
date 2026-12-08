# G24 — audit producer coverage: Sales

| Source | Candidate events | Data allowed | Excluded | Readiness |
|---|---|---|---|---|
| `leads` | `lead.created`, `lead.updated` | entity ID, status transition | title, source, score, notes, contact/account data | disposable contract only |
| `opportunities` | `opportunity.created`, `opportunity.updated` | entity ID, stage transition | title, amount, currency, probability, close date, notes | disposable contract only |

## Required invariants
- Workspace derived from persisted row; never from request payload.
- Account/contact composite foreign keys include workspace ID.
- Workspace ownership immutable.
- Audit write atomic with source mutation.
- No-op update emits no event; private-field-only edit emits redacted event.
- Active membership required for read; suspended membership denied.
- Browser role has no audit-feed write privileges.
- SECURITY DEFINER producer uses fixed empty search_path; actual owner and BYPASSRLS must be verified.
- This contract does not authorize a live migration or trigger deployment.
