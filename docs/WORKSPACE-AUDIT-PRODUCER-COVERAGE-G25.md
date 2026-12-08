# G25 — Operations audit coverage

| Source | Events | Allowed fields | Explicitly excluded |
|---|---|---|---|
| tasks | created, updated | entity ID; status transition | title, description, assignee, priority, due date |
| activities | created, updated | entity ID | subject, details, contact information |
| delivery_projects | created, updated | entity ID; status transition | name, notes, dates, owner |

Workspace attribution comes from the persisted row; actor from auth context. Composite FKs scope account/opportunity references to the same workspace. Audit insertion is transactionally coupled to the source mutation. Active membership gates read access; browser writes are denied.

This is a disposable PostgreSQL 17 contract, not a live Supabase migration or trigger deployment.
