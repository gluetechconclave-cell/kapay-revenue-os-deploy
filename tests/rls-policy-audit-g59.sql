-- G59 read-only RLS policy audit. Safe to run against a disposable or live
-- database: this script reads catalog metadata only and never reads business rows.
-- Any returned row is a finding to review; this script does not change policies.

-- 1) Public tables that are missing RLS.
select n.nspname as schema_name, c.relname as table_name, 'RLS_DISABLED' as finding
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relkind = 'r'
  and not c.relrowsecurity
order by c.relname;

-- 2) Broad authenticated SELECT policies that accept every authenticated user.
-- Specifically catches the current auth.uid() IS NOT NULL pattern.
select schemaname, tablename, policyname, qual as predicate,
       'AUTHENTICATED_READ_WITHOUT_ROW_OWNERSHIP_OR_DIRECTION_SCOPE' as finding
from pg_policies
where schemaname = 'public'
  and tablename <> 'directions' -- authenticated direction catalog is intentionally readable
  and cmd in ('SELECT', 'ALL')
  and roles::text like '%authenticated%'
  and (
    lower(coalesce(qual, '')) like '%auth.uid()%is not null%'
    or lower(coalesce(qual, '')) in ('true', '(true)')
  )
order by tablename, policyname;

-- 3) UPDATE policies missing WITH CHECK (potential ownership reassignment).
select schemaname, tablename, policyname, qual,
       'UPDATE_WITHOUT_WITH_CHECK' as finding
from pg_policies
where schemaname = 'public'
  and cmd in ('UPDATE', 'ALL')
  and roles::text like '%authenticated%'
  and with_check is null
order by tablename, policyname;

-- 4) Security-definer helper functions executable by anon.
-- Expected: zero rows. Review every new SECURITY DEFINER function separately.
select n.nspname as schema_name, p.proname as function_name,
       pg_get_function_identity_arguments(p.oid) as arguments,
       'ANON_CAN_EXECUTE_SECURITY_DEFINER' as finding
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname in ('public', 'private')
  and p.prosecdef
  and has_function_privilege('anon', p.oid, 'EXECUTE')
order by n.nspname, p.proname;
