-- KAPAY Revenue OS — tenant ownership preflight.
-- READ ONLY: SELECT-only. Safe for the existing Supabase project.
-- Do not append DDL, DML, SET ROLE, or transaction control to this file.
-- The query intentionally returns aggregate counts only; no row values or IDs.

-- Result set 1: owner-field coverage for core business records.
select 'accounts' as table_name, count(*) as row_count,
       count(created_by) as owner_populated,
       count(distinct created_by) as distinct_owners
from public.accounts
union all
select 'contacts', count(*), count(created_by), count(distinct created_by) from public.contacts
union all
select 'leads', count(*), count(owner_id), count(distinct owner_id) from public.leads
union all
select 'opportunities', count(*), count(owner_id), count(distinct owner_id) from public.opportunities
union all
select 'tasks', count(*), count(created_by), count(distinct created_by) from public.tasks
union all
select 'activities', count(*), count(created_by), count(distinct created_by) from public.activities
union all
select 'delivery_projects', count(*), count(owner_id), count(distinct owner_id) from public.delivery_projects
union all
select 'touchpoints', count(*), null::bigint, null::bigint from public.touchpoints
order by table_name;

-- Result set 2: parent/child ownership mismatches where both sides have an owner.
select 'contacts.account_creator_mismatch' as check_name, count(*) as mismatch_count
from public.contacts c join public.accounts a on a.id=c.account_id
where c.created_by is not null and a.created_by is not null and c.created_by<>a.created_by
union all
select 'leads.account_owner_mismatch', count(*)
from public.leads l join public.accounts a on a.id=l.account_id
where l.owner_id is not null and a.created_by is not null and l.owner_id<>a.created_by
union all
select 'leads.contact_owner_mismatch', count(*)
from public.leads l join public.contacts c on c.id=l.contact_id
where l.owner_id is not null and c.created_by is not null and l.owner_id<>c.created_by
union all
select 'opportunities.account_owner_mismatch', count(*)
from public.opportunities o join public.accounts a on a.id=o.account_id
where o.owner_id is not null and a.created_by is not null and o.owner_id<>a.created_by
union all
select 'opportunities.contact_owner_mismatch', count(*)
from public.opportunities o join public.contacts c on c.id=o.contact_id
where o.owner_id is not null and c.created_by is not null and o.owner_id<>c.created_by
union all
select 'tasks.account_creator_mismatch', count(*)
from public.tasks t join public.accounts a on a.id=t.account_id
where t.created_by is not null and a.created_by is not null and t.created_by<>a.created_by
union all
select 'tasks.opportunity_creator_mismatch', count(*)
from public.tasks t join public.opportunities o on o.id=t.opportunity_id
where t.created_by is not null and o.owner_id is not null and t.created_by<>o.owner_id
union all
select 'activities.account_creator_mismatch', count(*)
from public.activities x join public.accounts a on a.id=x.account_id
where x.created_by is not null and a.created_by is not null and x.created_by<>a.created_by
union all
select 'activities.contact_creator_mismatch', count(*)
from public.activities x join public.contacts c on c.id=x.contact_id
where x.created_by is not null and c.created_by is not null and x.created_by<>c.created_by
union all
select 'activities.opportunity_creator_mismatch', count(*)
from public.activities x join public.opportunities o on o.id=x.opportunity_id
where x.created_by is not null and o.owner_id is not null and x.created_by<>o.owner_id
union all
select 'delivery_projects.account_owner_mismatch', count(*)
from public.delivery_projects d join public.accounts a on a.id=d.account_id
where d.owner_id is not null and a.created_by is not null and d.owner_id<>a.created_by
union all
select 'delivery_projects.opportunity_owner_mismatch', count(*)
from public.delivery_projects d join public.opportunities o on o.id=d.opportunity_id
where d.owner_id is not null and o.owner_id is not null and d.owner_id<>o.owner_id
order by check_name;

-- Result set 3: affiliate setup records without an explicit creator/owner.
select 'affiliate_advertisers.created_by' as ownership_field,
       count(*) as row_count, count(created_by) as populated
from public.affiliate_advertisers
union all
select 'affiliate_applications.created_by', count(*), count(created_by) from public.affiliate_applications
union all
select 'affiliate_campaigns.owner_id', count(*), count(owner_id) from public.affiliate_campaigns
union all
select 'affiliate_campaigns.created_by', count(*), count(created_by) from public.affiliate_campaigns
union all
select 'affiliate_content.created_by', count(*), count(created_by) from public.affiliate_content
union all
select 'affiliate_networks.created_by', count(*), count(created_by) from public.affiliate_networks
union all
select 'affiliate_offers.created_by', count(*), count(created_by) from public.affiliate_offers
union all
select 'affiliate_programs.created_by', count(*), count(created_by) from public.affiliate_programs
order by ownership_field;

-- Result set 4: confirm workspace_id is not yet present on the inspected tables.
select t.table_name,
       exists (
         select 1 from information_schema.columns c
         where c.table_schema='public'
           and c.table_name=t.table_name
           and c.column_name='workspace_id'
       ) as has_workspace_id
from (values
 ('accounts'),('contacts'),('leads'),('opportunities'),('tasks'),('activities'),
 ('delivery_projects'),('touchpoints'),('affiliate_advertisers'),('affiliate_applications'),
 ('affiliate_campaigns'),('affiliate_content'),('affiliate_networks'),('affiliate_offers'),
 ('affiliate_programs'),('affiliate_clicks'),('affiliate_conversions'),
 ('affiliate_commissions'),('affiliate_expenses'),('affiliate_payouts')
) as t(table_name)
order by t.table_name;

-- Result set 5: RLS status for inspected business tables.
select c.relname as table_name,
       c.relrowsecurity as rls_enabled,
       c.relforcerowsecurity as force_rls,
       count(p.policyname) as policy_count
from pg_class c
join pg_namespace n on n.oid=c.relnamespace
left join pg_policies p on p.schemaname=n.nspname and p.tablename=c.relname
where n.nspname='public' and c.relkind='r'
  and c.relname in (
    'accounts','contacts','leads','opportunities','tasks','activities',
    'delivery_projects','touchpoints','affiliate_advertisers','affiliate_applications',
    'affiliate_campaigns','affiliate_content','affiliate_networks','affiliate_offers',
    'affiliate_programs','affiliate_clicks','affiliate_conversions',
    'affiliate_commissions','affiliate_expenses','affiliate_payouts'
  )
group by c.relname,c.relrowsecurity,c.relforcerowsecurity
order by c.relname;
