-- G21 workspace audit producer readiness preflight.
-- READ-ONLY CATALOG INSPECTION ONLY. NOT A DEPLOYMENT OR MIGRATION SCRIPT.
-- Safe to run repeatedly; does not call application functions or modify data/schema.
-- Run only in an explicitly selected environment. No Production execution is implied.

-- 1) Presence, RLS state, and row-security policies for expected relations.
with expected(schema_name, relation_name, purpose) as (
  values
    ('public','workspace_audit_events','redacted workspace-facing audit feed'),
    ('private','workspace_memberships','membership event source'),
    ('private','workspace_invitations','invitation event source')
)
select
  e.schema_name,
  e.relation_name,
  e.purpose,
  c.oid is not null as relation_exists,
  coalesce(c.relrowsecurity,false) as rls_enabled,
  coalesce(c.relforcerowsecurity,false) as rls_forced,
  coalesce(c.relkind::text,'missing') as relation_kind,
  coalesce((
    select jsonb_agg(jsonb_build_object(
      'policy',p.polname,
      'command',p.polcmd,
      'roles',array(
        select case when role_oid=0 then 'PUBLIC' else pg_get_userbyid(role_oid) end
        from unnest(p.polroles) as policy_role(role_oid)
      ),
      'using',pg_get_expr(p.polqual,p.polrelid),
      'with_check',pg_get_expr(p.polwithcheck,p.polrelid)
    ) order by p.polname)
    from pg_policy p where p.polrelid=c.oid
  ),'[]'::jsonb) as policies
from expected e
left join pg_namespace n on n.nspname=e.schema_name
left join pg_class c on c.relnamespace=n.oid and c.relname=e.relation_name
order by e.schema_name,e.relation_name;

-- 2) Every non-internal trigger attached to either membership source.
-- This discovers actual attached trigger functions instead of assuming names.
with source_relations as (
  select to_regclass('private.workspace_memberships') as oid
  union all
  select to_regclass('private.workspace_invitations')
)
select
  ns.nspname as source_schema,
  rel.relname as source_table,
  trg.tgname as trigger_name,
  pg_get_triggerdef(trg.oid,true) as trigger_definition,
  fn_ns.nspname as function_schema,
  fn.proname as function_name,
  fn.prosecdef as security_definer,
  owner_role.rolname as function_owner,
  owner_role.rolbypassrls as owner_bypasses_rls,
  fn.proconfig as function_settings,
  coalesce((
    select bool_or(setting like 'search_path=%' and
      (setting='search_path=""' or setting='search_path='))
    from unnest(coalesce(fn.proconfig,array[]::text[])) setting
  ),false) as has_fixed_empty_search_path
from source_relations sr
join pg_class rel on rel.oid=sr.oid
join pg_namespace ns on ns.oid=rel.relnamespace
join pg_trigger trg on trg.tgrelid=rel.oid and not trg.tgisinternal
join pg_proc fn on fn.oid=trg.tgfoid
join pg_namespace fn_ns on fn_ns.oid=fn.pronamespace
join pg_roles owner_role on owner_role.oid=fn.proowner
order by ns.nspname,rel.relname,trg.tgname;

-- 3) Trigger function execute ACLs. PUBLIC grants are shown explicitly;
-- inherited privileges are not hidden behind has_function_privilege().
with trigger_functions as (
  select distinct trg.tgfoid as function_oid
  from pg_trigger trg
  where not trg.tgisinternal
    and trg.tgrelid in (
      to_regclass('private.workspace_memberships'),
      to_regclass('private.workspace_invitations')
    )
)
select
  fn_ns.nspname as function_schema,
  fn.proname as function_name,
  pg_get_function_identity_arguments(fn.oid) as identity_arguments,
  case when acl.grantee=0 then 'PUBLIC' else grantee.rolname end as grantee,
  acl.privilege_type,
  acl.is_grantable
from trigger_functions tf
join pg_proc fn on fn.oid=tf.function_oid
join pg_namespace fn_ns on fn_ns.oid=fn.pronamespace
left join lateral aclexplode(coalesce(fn.proacl,acldefault('f',fn.proowner))) acl on true
left join pg_roles grantee on grantee.oid=acl.grantee
order by fn_ns.nspname,fn.proname,grantee;

-- 4) Table grants for the workspace-facing feed.
select
  to_regclass('public.workspace_audit_events') is not null as feed_relation_exists,
  case when to_regclass('public.workspace_audit_events') is not null then has_table_privilege('anon',to_regclass('public.workspace_audit_events'),'SELECT') else false end as anon_can_select,
  case when to_regclass('public.workspace_audit_events') is not null then has_table_privilege('authenticated',to_regclass('public.workspace_audit_events'),'SELECT') else false end as authenticated_can_select,
  case when to_regclass('public.workspace_audit_events') is not null then has_table_privilege('anon',to_regclass('public.workspace_audit_events'),'INSERT') else false end as anon_can_insert,
  case when to_regclass('public.workspace_audit_events') is not null then has_table_privilege('authenticated',to_regclass('public.workspace_audit_events'),'INSERT') else false end as authenticated_can_insert,
  case when to_regclass('public.workspace_audit_events') is not null then has_table_privilege('anon',to_regclass('public.workspace_audit_events'),'UPDATE') else false end as anon_can_update,
  case when to_regclass('public.workspace_audit_events') is not null then has_table_privilege('authenticated',to_regclass('public.workspace_audit_events'),'UPDATE') else false end as authenticated_can_update,
  case when to_regclass('public.workspace_audit_events') is not null then has_table_privilege('anon',to_regclass('public.workspace_audit_events'),'DELETE') else false end as anon_can_delete,
  case when to_regclass('public.workspace_audit_events') is not null then has_table_privilege('authenticated',to_regclass('public.workspace_audit_events'),'DELETE') else false end as authenticated_can_delete;

-- 5) Event feed columns: inspect exact schema and flag fields that must never
-- be copied into the redacted workspace-facing table.
with sensitive(column_name) as (
  values
    ('email'),('email_normalized'),('token'),('token_hash'),('token_digest'),
    ('raw_body'),('body'),('metadata'),('notes'),('phone'),
    ('tax_id'),('bank_account'),('payment_instrument')
)
select
  c.column_name,
  c.data_type,
  c.is_nullable,
  (s.column_name is not null) as flagged_sensitive_column
from information_schema.columns c
left join sensitive s on s.column_name=c.column_name
where c.table_schema='public' and c.table_name='workspace_audit_events'
order by c.ordinal_position;

-- 6) Presence of event allowlist/check constraints and attached producers.
select
  con.conname,
  pg_get_constraintdef(con.oid,true) as definition,
  con.contype
from pg_constraint con
where con.conrelid=to_regclass('public.workspace_audit_events')
order by con.conname;

-- 7) Expected producer trigger inventory. Missing rows are not silently treated
-- as success; compare this result with the G20 draft and G21 coverage document.
with expected(source_schema,source_table,trigger_name) as (
  values
    ('private','workspace_memberships','workspace_membership_audit_feed_insert'),
    ('private','workspace_memberships','workspace_membership_audit_feed_update'),
    ('private','workspace_invitations','workspace_invitation_audit_feed_insert'),
    ('private','workspace_invitations','workspace_invitation_audit_feed_update')
)
select
  e.source_schema,e.source_table,e.trigger_name,
  c.oid is not null as source_relation_exists,
  t.oid is not null as trigger_exists,
  coalesce(t.tgenabled::text,'missing') as trigger_enabled_state
from expected e
left join pg_namespace n on n.nspname=e.source_schema
left join pg_class c on c.relnamespace=n.oid and c.relname=e.source_table
left join pg_trigger t on t.tgrelid=c.oid and t.tgname=e.trigger_name and not t.tgisinternal
order by e.source_schema,e.source_table,e.trigger_name;

-- 8) Readiness summary. A human must review every row above; this query is not
-- a green-light signal and intentionally does not mutate or call producer code.
select
  current_database() as inspected_database,
  current_user as inspected_as,
  current_timestamp as inspected_at,
  'READ ONLY — NOT AUTHORIZATION TO DEPLOY OR ENABLE AUDIT UI' as boundary;
