-- READ-ONLY preflight for tracking-link and event tenant migration.
\set ON_ERROR_STOP on

select 'affiliate_tracking_links' table_name,count(*) total_rows,count(*) filter(where workspace_id is null) null_workspace_rows
from public.affiliate_tracking_links
union all
select 'affiliate_clicks',count(*),count(*) filter(where workspace_id is null)
from public.affiliate_clicks
union all
select 'affiliate_conversions',count(*),count(*) filter(where workspace_id is null)
from public.affiliate_conversions;

select
 count(*) filter(where l.campaign_id is null) links_without_campaign,
 count(*) filter(where l.campaign_id is not null and c.id is null) orphan_campaign_links,
 count(*) filter(where l.campaign_id is not null and c.id is not null and l.direction_id is distinct from c.direction_id) direction_mismatches,
 count(*) filter(where l.campaign_id is not null and c.id is not null and c.workspace_id is null) campaign_workspace_unresolved
from public.affiliate_tracking_links l
left join public.affiliate_campaigns c on c.id=l.campaign_id;

select
 count(*) filter(where c.tracking_link_id is null) as clicks_without_tracking_link,
 count(*) filter(where c.tracking_link_id is not null and l.id is null) as clicks_with_orphan_link
from public.affiliate_clicks c
left join public.affiliate_tracking_links l on l.id=c.tracking_link_id;

select
 count(*) filter(where c.click_id is null) as conversions_without_click,
 count(*) filter(where c.click_id is not null and k.id is null) as conversions_with_orphan_click
from public.affiliate_conversions c
left join public.affiliate_clicks k on k.id=c.click_id;

select tablename,policyname,permissive,roles,cmd,qual,with_check
from pg_policies
where schemaname='public'
  and tablename in ('affiliate_tracking_links','affiliate_clicks','affiliate_conversions')
order by tablename,cmd,permissive,policyname;
