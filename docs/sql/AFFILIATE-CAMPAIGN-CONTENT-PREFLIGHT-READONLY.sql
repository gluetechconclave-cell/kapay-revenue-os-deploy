-- READ-ONLY post-migration preflight for affiliate campaign/content ownership.
-- Run only after identity and affiliate campaign/content drafts in staging.
\set ON_ERROR_STOP on

select 'affiliate_campaigns' as table_name,
       count(*) as total_rows,
       count(*) filter(where workspace_id is null) as null_workspace_rows
from public.affiliate_campaigns
union all
select 'affiliate_content',count(*),count(*) filter(where workspace_id is null)
from public.affiliate_content;

select
  count(*) filter(where c.campaign_id is not null and p.id is null) as orphan_campaign_links,
  count(*) filter(where c.campaign_id is not null and p.id is not null and c.workspace_id is distinct from p.workspace_id) as campaign_workspace_mismatches,
  count(*) filter(where c.campaign_id is not null and p.id is not null and c.direction_id is distinct from p.direction_id) as campaign_direction_mismatches
from public.affiliate_content c
left join public.affiliate_campaigns p on p.id=c.campaign_id;

select c.relname as table_name,c.relrowsecurity as rls_enabled,c.relforcerowsecurity as force_rls
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relname in ('affiliate_campaigns','affiliate_content') and c.relkind='r'
order by c.relname;

select tablename,policyname,permissive,roles,cmd,qual,with_check
from pg_policies
where schemaname='public' and tablename in ('affiliate_campaigns','affiliate_content')
order by tablename,cmd,permissive,policyname;
