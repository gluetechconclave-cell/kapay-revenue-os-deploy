# Explicit legacy workspace mapping contract

This isolated PostgreSQL contract simulates the only acceptable legacy backfill pattern: a reviewed, explicit Auth user → workspace mapping.

## Rules

- The Auth user key is explicit and unique in the mapping table.
- A workspace can be assigned to only one legacy owner in this single-owner bootstrap model.
- Core rows are backfilled only when their existing owner/creator matches that mapping.
- Rows with NULL or unmapped owners stay NULL and are reported for manual disposition.
- Affiliate reference/setup rows with NULL owner evidence stay unmapped.
- Touchpoints are mapped only when at least one parent exists and every populated parent resolves to the same workspace.
- Orphan touchpoints and rows with conflicting parent workspaces remain unmapped.
- No fallback to the first Auth user, first workspace, direction_id, timestamps, or arbitrary parent is allowed.

The test is a simulation, not a production backfill script. Production execution still requires an approved mapping, a fresh preflight, isolated migration rehearsal, RLS tests and explicit deployment authorization.

Run via `tests/tenant-rls-contract.yml` with PostgreSQL 17.
