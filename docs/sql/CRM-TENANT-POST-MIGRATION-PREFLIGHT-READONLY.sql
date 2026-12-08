-- KAPAY Revenue OS — post-migration CRM tenant validation (READ ONLY).
-- Run only after the additive CRM workspace migration has been applied to a
-- disposable/staging database. This script is SELECT-only and never backfills.
\set ON_ERROR_STOP on

-- 1) Null workspace ownership. Every count must be zero before NOT NULL.
select 'accounts' as table_name, count(*) as null_workspace_rows from public.accounts where workspace_id is null
union all select 'contacts', count(*) from public.contacts where workspace_id is null
union all select 'leads', count(*) from public.leads where workspace_id is null
union all select 'opportunities', count(*) from public.opportunities where workspace_id is null
union all select 'tasks', count(*) from public.tasks where workspace_id is null
union all select 'activities', count(*) from public.activities where workspace_id is null
union all select 'delivery_projects', count(*) from public.delivery_projects where workspace_id is null
order by table_name;

-- 2) Cross-workspace parent-child links. Every count must be zero.
select 'contacts.account_id -> accounts' as relationship, count(*) as mismatches
from public.contacts c join public.accounts a on a.id=c.account_id
where c.account_id is not null and c.workspace_id is distinct from a.workspace_id
union all
select 'leads.account_id -> accounts', count(*) from public.leads c join public.accounts a on a.id=c.account_id
where c.account_id is not null and c.workspace_id is distinct from a.workspace_id
union all
select 'leads.contact_id -> contacts', count(*) from public.leads c join public.contacts p on p.id=c.contact_id
where c.contact_id is not null and c.workspace_id is distinct from p.workspace_id
union all
select 'opportunities.account_id -> accounts', count(*) from public.opportunities c join public.accounts p on p.id=c.account_id
where c.account_id is not null and c.workspace_id is distinct from p.workspace_id
union all
select 'opportunities.contact_id -> contacts', count(*) from public.opportunities c join public.contacts p on p.id=c.contact_id
where c.contact_id is not null and c.workspace_id is distinct from p.workspace_id
union all
select 'tasks.account_id -> accounts', count(*) from public.tasks c join public.accounts p on p.id=c.account_id
where c.account_id is not null and c.workspace_id is distinct from p.workspace_id
union all
select 'tasks.opportunity_id -> opportunities', count(*) from public.tasks c join public.opportunities p on p.id=c.opportunity_id
where c.opportunity_id is not null and c.workspace_id is distinct from p.workspace_id
union all
select 'activities.account_id -> accounts', count(*) from public.activities c join public.accounts p on p.id=c.account_id
where c.account_id is not null and c.workspace_id is distinct from p.workspace_id
union all
select 'activities.contact_id -> contacts', count(*) from public.activities c join public.contacts p on p.id=c.contact_id
where c.contact_id is not null and c.workspace_id is distinct from p.workspace_id
union all
select 'activities.opportunity_id -> opportunities', count(*) from public.activities c join public.opportunities p on p.id=c.opportunity_id
where c.opportunity_id is not null and c.workspace_id is distinct from p.workspace_id
union all
select 'delivery_projects.account_id -> accounts', count(*) from public.delivery_projects c join public.accounts p on p.id=c.account_id
where c.account_id is not null and c.workspace_id is distinct from p.workspace_id
union all
select 'delivery_projects.opportunity_id -> opportunities', count(*) from public.delivery_projects c join public.opportunities p on p.id=c.opportunity_id
where c.opportunity_id is not null and c.workspace_id is distinct from p.workspace_id
order by relationship;

-- 3) Orphan references (must be zero; existing FK constraints should also hold).
select 'contacts.account_id' as relationship, count(*) as orphans
from public.contacts c left join public.accounts p on p.id=c.account_id
where c.account_id is not null and p.id is null
union all select 'leads.account_id', count(*) from public.leads c left join public.accounts p on p.id=c.account_id where c.account_id is not null and p.id is null
union all select 'leads.contact_id', count(*) from public.leads c left join public.contacts p on p.id=c.contact_id where c.contact_id is not null and p.id is null
union all select 'opportunities.account_id', count(*) from public.opportunities c left join public.accounts p on p.id=c.account_id where c.account_id is not null and p.id is null
union all select 'opportunities.contact_id', count(*) from public.opportunities c left join public.contacts p on p.id=c.contact_id where c.contact_id is not null and p.id is null
union all select 'tasks.account_id', count(*) from public.tasks c left join public.accounts p on p.id=c.account_id where c.account_id is not null and p.id is null
union all select 'tasks.opportunity_id', count(*) from public.tasks c left join public.opportunities p on p.id=c.opportunity_id where c.opportunity_id is not null and p.id is null
union all select 'activities.account_id', count(*) from public.activities c left join public.accounts p on p.id=c.account_id where c.account_id is not null and p.id is null
union all select 'activities.contact_id', count(*) from public.activities c left join public.contacts p on p.id=c.contact_id where c.contact_id is not null and p.id is null
union all select 'activities.opportunity_id', count(*) from public.activities c left join public.opportunities p on p.id=c.opportunity_id where c.opportunity_id is not null and p.id is null
union all select 'delivery_projects.account_id', count(*) from public.delivery_projects c left join public.accounts p on p.id=c.account_id where c.account_id is not null and p.id is null
union all select 'delivery_projects.opportunity_id', count(*) from public.delivery_projects c left join public.opportunities p on p.id=c.opportunity_id where c.opportunity_id is not null and p.id is null
order by relationship;



-- 4) Effective policy inventory. Review every permissive policy before cutover:
-- restrictive workspace policies AND together with permissive direction policies.
select
  schemaname,
  tablename,
  policyname,
  permissive,
  roles,
  cmd,
  qual,
  with_check
from pg_policies
where schemaname = 'public'
  and tablename in (
    'accounts','contacts','leads','opportunities','tasks','activities','delivery_projects'
  )
order by tablename, cmd, permissive, policyname;

-- 5) RLS state and table grants. FORCE RLS must be true after cutover.
select
  c.relname as table_name,
  c.relrowsecurity as rls_enabled,
  c.relforcerowsecurity as force_rls,
  has_table_privilege('authenticated', c.oid, 'SELECT') as authenticated_select,
  has_table_privilege('authenticated', c.oid, 'INSERT') as authenticated_insert,
  has_table_privilege('authenticated', c.oid, 'UPDATE') as authenticated_update,
  has_table_privilege('authenticated', c.oid, 'DELETE') as authenticated_delete
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relname in (
    'accounts','contacts','leads','opportunities','tasks','activities','delivery_projects'
  )
  and c.relkind = 'r'
order by c.relname;

-- This file intentionally has no DDL/DML, no automatic repair and no assumptions
-- about ownership of legacy rows. Investigate any non-zero result manually.
