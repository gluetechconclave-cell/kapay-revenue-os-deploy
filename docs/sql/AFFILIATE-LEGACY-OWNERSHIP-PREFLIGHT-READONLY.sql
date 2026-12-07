-- G9 repeatable read-only preflight for affiliate legacy ownership.
-- Run only in a read-only transaction. No DDL/DML or ownership inference.
begin read only;

-- Populated affiliate records by direction.
select d.code,d.name,x.table_name,x.row_count
from public.directions d
join (
  select 'affiliate_advertisers'::text table_name,direction_id,count(*) row_count from public.affiliate_advertisers group by direction_id
  union all select 'affiliate_applications',direction_id,count(*) from public.affiliate_applications group by direction_id
  union all select 'affiliate_campaigns',direction_id,count(*) from public.affiliate_campaigns group by direction_id
  union all select 'affiliate_content',direction_id,count(*) from public.affiliate_content group by direction_id
  union all select 'affiliate_networks',direction_id,count(*) from public.affiliate_networks group by direction_id
  union all select 'affiliate_offers',direction_id,count(*) from public.affiliate_offers group by direction_id
  union all select 'affiliate_payout_routes',direction_id,count(*) from public.affiliate_payout_routes group by direction_id
  union all select 'affiliate_programs',direction_id,count(*) from public.affiliate_programs group by direction_id
) x on x.direction_id=d.id
order by d.code,x.table_name;

-- Existing ownership-column coverage; NULL is unknown, never permission to assign.
select 'affiliate_advertisers' table_name,count(*) total,count(created_by) attributed,count(*)-count(created_by) unattributed from public.affiliate_advertisers
union all select 'affiliate_networks',count(*),count(created_by),count(*)-count(created_by) from public.affiliate_networks
union all select 'affiliate_campaigns',count(*),count(owner_id),count(*)-count(owner_id) from public.affiliate_campaigns
union all select 'affiliate_expenses',count(*),count(created_by),count(*)-count(created_by) from public.affiliate_expenses
union all select 'affiliate_payouts',count(*),count(created_by),count(*)-count(created_by) from public.affiliate_payouts
order by table_name;

-- User payout profiles are personal records, not workspace-shared finance records.
select count(*) as user_affiliate_payout_profile_rows
from public.user_affiliate_payout_profiles;

rollback;
