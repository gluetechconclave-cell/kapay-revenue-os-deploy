# G49 — Supabase security, performance and health advisor audit

**Status:** read-only advisor inspection. No database changes.

## Project status

- Supabase project: `oliyosohbvroweyywzhf`
- Database: PostgreSQL 17.12
- Project status: ACTIVE_HEALTHY
- Security checks: complete
- Performance checks: complete
- Health checks: complete; no health issues reported

## Security findings

1. **Leaked Password Protection Disabled** — warning. Supabase Auth is not currently checking new passwords against compromised-password data. Recommended action: review and enable Leaked Password Protection in Auth security settings after owner approval. No setting was changed.
   - Documentation: [Password strength and leaked password protection](https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection)
2. **RLS Enabled No Policy** — informational warning on `private.direction_memberships` and `private.user_roles`. A read-only privilege check confirmed that neither `anon` nor `authenticated` has table SELECT/INSERT/UPDATE/DELETE grants. The warning is not evidence of direct Data API exposure. Keep these tables inaccessible; do not add broad policies merely to silence the linter.

## Performance findings

1. **Multiple permissive SELECT policies** on `public.affiliate_payout_routes` for authenticated users:
   - `DIR06 editors manage payout routes`
   - `DIR06 members read payout routes`
   Review whether these can be consolidated without changing DIR-06 authorization semantics.
   - Documentation: [Multiple permissive policies](https://supabase.com/docs/guides/database/database-linter?lint=0006_multiple_permissive_policies)
2. **Unindexed foreign keys** on `public.user_affiliate_payout_profiles`:
   - `direction_id`
   - `network_id`
   Add covering indexes in a reviewed migration when staging is available.
   - Documentation: [Unindexed foreign keys](https://supabase.com/docs/guides/database/database-linter?lint=0001_unindexed_foreign_keys)
3. **56 unused-index findings**. Do not drop these automatically: the project has a very small dataset and limited usage history, so "unused" may reflect insufficient workload rather than unnecessary indexes.
   - Documentation: [Unused indexes](https://supabase.com/docs/guides/database/database-linter?lint=0005_unused_index)

## Priority

- **P1:** enable leaked password protection after explicit approval.
- **P1:** preserve private membership tables as non-exposed; periodically re-check grants.
- **P2:** reconcile duplicate permissive payout-route SELECT policies.
- **P2:** add the two missing FK indexes in a reviewed staging migration.
- **P3:** collect representative workload before considering any unused-index removal.

## Boundaries

No SQL DDL/DML, policy changes, index creation/drop, Auth configuration changes, Production writes, deployment, paid resource or new Supabase branch was performed. This report is an advisor snapshot; rerun before any migration.
