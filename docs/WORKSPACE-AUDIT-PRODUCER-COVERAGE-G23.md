# G23 — CRM audit producer coverage

**Status:** disposable contract only; no live producer.  
**Source tables:** \`public.accounts\`, \`public.contacts\`.

| Control | Contract |
|---|---|
| Workspace attribution | Read from persisted \`NEW.workspace_id\`; never caller-supplied |
| Actor | Authenticated \`auth.uid()\`; nullable only for a separately approved system path |
| Entity reference | Fixed table name + UUID primary key |
| Event names | Closed allowlist: account/contact created/updated |
| Status | Only old/new status values; only when status changes |
| PII | Name, email, phone, address and notes excluded |
| Arbitrary payload | No JSON snapshots, raw request or free-form metadata |
| Parent relation | Contact account composite FK includes workspace ID |
| Ownership change | Workspace ID immutable after insert |
| No-op | No event |
| PII-only update | Redacted updated event, no field-level detail |
| Atomicity | Source mutation and audit insert share one transaction |
| RLS | Active membership + operations domain |
| Browser writes | No audit-feed mutation grants |
| Trigger hardening | SECURITY DEFINER, empty search_path, trusted owner/BYPASSRLS verified |

## Sequence

1. CRM workspace ownership/backfill and relational constraints.
2. Membership RLS and cross-workspace tests.
3. Audit feed table and domain policies.
4. Verify trigger function owner, ACL, FORCE RLS and actual trigger attachment.
5. Install account producer in isolated staging; test.
6. Install contact producer in isolated staging; test composite parent and PII redaction.
7. Verify fresh-transaction revocation, rollback and observability.
8. Enable audit UI only after all staging gates pass.

Sales, operations and affiliate producers remain separate stages. No event producer is authorized solely by this document.
