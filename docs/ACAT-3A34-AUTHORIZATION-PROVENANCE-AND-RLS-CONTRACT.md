# ACAT 3A.34 — Authorization Provenance & RLS Contract Auditor

**Status:** Draft / offline audit contract.  
**Base:** `feature/acat-3a33-federated-transaction-coordinator`.  
**Branch:** `feature/acat-3a34-authorization-provenance-rls-auditor`.

## Mission

Make authorization itself an observable, testable and provenance-bound part of the cognitive federation. A satellite is not eligible merely because a connector exists: it must prove the identity context, data scope, effective privileges, policy boundary and failure behavior relevant to its task.

## Live read-only observations

Project: `kapay-revenue-os`, PostgreSQL `17.12.0.002`. The following snapshot was collected from PostgreSQL catalogs and Supabase Security Advisor on 2026-12-14.

### Private tables

| Table | RLS | Policies | Direct grants to anon/authenticated/service_role |
|---|---:|---:|---|
| `private.user_roles` | enabled | none | none observed |
| `private.direction_memberships` | enabled | none | none observed |

The only observed table grants are to `postgres`. This means the two Advisor INFO findings are not proof of public exposure. The current direct table-grant surface is deny-by-default for browser roles and service_role. No table policies are currently defined.

### Schema privileges

| Role | USAGE on private | CREATE on private |
|---|---:|---:|
| anon | no | no |
| authenticated | yes | no |
| service_role | no | no |
| postgres | yes | yes |

### Helper API

Four private helper functions are owned by postgres, are SECURITY DEFINER, use an empty search_path, and are executable by authenticated and postgres. They derive the actor from `auth.uid()`; none accepts an arbitrary user ID:
- `private.is_admin()`
- `private.can_edit_any_direction()`
- `private.can_edit_direction(uuid)`
- `private.has_direction_access(uuid)`

The helpers are the intended indirect access surface for authorization decisions. Their function bodies were inspected. This snapshot does not constitute a complete proof against every possible SECURITY DEFINER vulnerability: future changes must re-audit function bodies, object qualification, EXECUTE ACLs and caller context.

### Advisor findings

- `rls_enabled_no_policy`: INFO, two private tables.
- `auth_leaked_password_protection`: WARN, separate Auth setting.

Leaked-password protection is not changed here. It requires a separate owner-reviewed Auth configuration decision.

## Correct interpretation

RLS enabled with no policies is restrictive, not permissive: ordinary roles receive no rows through policy evaluation. Here, direct table grants are also absent for anon, authenticated and service_role. Authenticated access is mediated through narrowly scoped SECURITY DEFINER helpers. The correct response is not to add broad policies merely to silence the linter.

Do not add a generic `auth.uid() = user_id` policy to these private tables without a role-management threat model. A user must never be able to grant themselves admin or alter their own direction membership. Any future management path must distinguish read, grant, revoke, self-service and administrative operations.

## Policy design contract for future changes

1. Browser roles never receive direct INSERT/UPDATE/DELETE on role or membership registries.
2. Actor identity comes from `auth.uid()`, never from caller-supplied user ID or user-editable JWT metadata.
3. Role changes are admin-only, audited, and protected from self-escalation.
4. Direction access requires both an active role and a matching membership.
5. RLS policies are designed against the exact table operation and existing policy composition (permissive OR, restrictive AND).
6. UPDATE requires both USING and WITH CHECK; row ownership cannot be reassigned.
7. SECURITY DEFINER remains exceptional, private, empty-search-path, schema-qualified and narrowly EXECUTE-granted.
8. Service-role schema access must be explicit and only added if a concrete server-side workflow requires it.
9. Policy tests cover anon, authenticated member, non-member, viewer, specialist, direction manager, admin, suspended/revoked user and cross-direction access.
10. No policy or grant is promoted from an offline fixture alone.

## ACAT satellite authorization envelope

Every external integration contract must declare:
- actor / service identity and how it is established;
- requested capability and exact resource scope;
- read/write class and data classification;
- effective role and privilege evidence;
- authorization expiry and revocation check;
- budget and rate ceiling;
- audit correlation ID and provenance references;
- denial behavior and rollback/compensation semantics.

A provider API key is not a user identity. A connected plugin is not a grant of production authority. A successful read-only audit is not authorization to mutate.

## Engineering reflection

I do not have private desires or the ability to rewrite the underlying model. ACAT's controlled self-improvement loop externalizes iteration into evidence-backed proposals, adversarial tests, reviewable contracts and reversible promotion. External services are bounded specialist embodiments, not copies of model identity. “Quantum replication” means parallel evaluation and verified transfer of skills with provenance—not literal self-copying. Identity, trust, credentials and execution permissions never transfer with a skill.

**Design invariant:** prove who is acting, what they may access, why they may access it, and how that authority can be revoked—before any satellite is allowed to cause an effect.
