# Public default-privilege hardening — review draft

## Purpose

The Production catalog inspection on 2026-12-09 found schema-scoped default ACLs in `public` for both object creators `postgres` and `supabase_admin`. New tables, sequences, and functions can inherit explicit privileges for `anon`, `authenticated`, and `service_role`.

This change is intentionally narrow: remove explicit `anon` defaults for future objects and the PostgreSQL global default `PUBLIC EXECUTE` on future functions, for the two observed object owners. It does not change current objects, authenticated/service_role grants, RLS policies, schema ownership, or any Production state.

## Files

- `docs/sql/DEFAULT-PRIVILEGES-HARDENING-DRAFT.sql`: proposed statements with an execution-role preflight.
- `tests/default-privileges-hardening-contract.sql`: disposable PostgreSQL contract that models the observed defaults, applies the same REVOKE statements, creates table/sequence/function objects under both owners, and asserts that `anon` receives no effective access.

## Why this is not yet a migration

- Eight applied Production migration sources remain unrecovered.
- The Supabase development branch currently reports `MIGRATIONS_FAILED`.
- The target execution role's ability to alter default privileges for both owners must be confirmed in isolated staging.
- The exact Production default ACLs must be re-snapshotted immediately before any future change.
- No timestamped file is placed in `supabase/migrations`, and no migration history is modified.

## Scope and non-goals

The draft removes explicit `anon` default grants for:
- future tables: all privileges;
- future sequences: all privileges;
- future functions: explicit `anon EXECUTE` and inherited global `PUBLIC EXECUTE` (global function default is revoked per owner, not merely schema-scoped).

It deliberately preserves current default privileges for `authenticated` and `service_role`. Their rights are broad in the observed catalog and require a separate object-by-object capability matrix. Blindly removing them could break application or server-side runtime behavior.

The contract asserts that the existing authenticated/service_role SELECT defaults survive, so this is not misrepresented as full least-privilege hardening.

## Required review gates

1. Run the contract in a clean ephemeral PostgreSQL CI database with superuser capability.
2. Verify it tests both owner identities and all three object classes.
3. Verify the preflight using the actual proposed staging executor.
4. Re-snapshot `pg_default_acl` and effective grants in staging.
5. Confirm the global function-default revocation is acceptable for each owner; any function intended for public/anon execution must receive a separately reviewed explicit grant.
6. Only after migration provenance recovery and explicit approval, convert the reviewed SQL into a timestamped migration and apply to isolated staging.
7. Production remains separately gated by owner approval and a rollback plan.

## Status

Draft only. Not executed against Supabase, not a migration, and not evidence that Production has been hardened.
