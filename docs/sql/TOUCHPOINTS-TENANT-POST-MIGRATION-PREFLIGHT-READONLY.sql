-- READ-ONLY post-migration validation for touchpoints tenant ownership.
-- Run only after identity + CRM + touchpoints additive drafts in a disposable DB.
\set ON_ERROR_STOP on

select
  count(*) filter (where workspace_id is null) as null_workspace_rows,
  count(*) filter (where account_id is null and contact_id is null) as parentless_rows
from public.touchpoints;

select
  count(*) filter (where t.account_id is not null and a.id is null) as orphan_account_links,
  count(*) filter (where t.contact_id is not null and c.id is null) as orphan_contact_links,
  count(*) filter (where t.account_id is not null and a.id is not null and t.workspace_id is distinct from a.workspace_id) as account_workspace_mismatches,
  count(*) filter (where t.contact_id is not null and c.id is not null and t.workspace_id is distinct from c.workspace_id) as contact_workspace_mismatches,
  count(*) filter (where a.id is not null and c.id is not null and a.workspace_id is distinct from c.workspace_id) as parent_workspace_mismatches
from public.touchpoints t
left join public.accounts a on a.id=t.account_id
left join public.contacts c on c.id=t.contact_id;

select policyname,permissive,roles,cmd,qual,with_check
from pg_policies
where schemaname='public' and tablename='touchpoints'
order by cmd,permissive,policyname;

select c.relname as table_name,c.relrowsecurity as rls_enabled,c.relforcerowsecurity as force_rls,
 has_table_privilege('authenticated',c.oid,'SELECT') as authenticated_select,
 has_table_privilege('authenticated',c.oid,'INSERT') as authenticated_insert,
 has_table_privilege('authenticated',c.oid,'UPDATE') as authenticated_update,
 has_table_privilege('authenticated',c.oid,'DELETE') as authenticated_delete
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relname='touchpoints' and c.relkind='r';
