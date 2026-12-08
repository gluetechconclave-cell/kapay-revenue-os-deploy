-- G22: exercise G21 catalog preflight against absent and safe/unsafe fixtures.
-- Runs only in disposable PostgreSQL 17. Entire fixture is rolled back.
\set ON_ERROR_STOP on
begin;

-- Baseline: the objects are intentionally absent. The preflight must return
-- explicit "missing" rows rather than throwing on missing relations.
\ir ../docs/sql/WORKSPACE-AUDIT-PRODUCER-PREFLIGHT-READONLY-G21.sql

create role authenticated nologin;
create role anon nologin;
create role g22_trusted_audit_owner nologin bypassrls;

create schema auth;
create schema private;
create or replace function auth.uid()
returns uuid language sql stable set search_path=''
as $$ select null::uuid $$;

create table public.workspace_audit_events (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null,
  event_domain text not null check (event_domain in ('operations','finance','security')),
  event_type text not null check (event_type in ('member.invited','member.activated')),
  entity_table text not null,
  entity_id uuid,
  status_before text,
  status_after text,
  role_before text,
  role_after text,
  amount_before numeric(14,2),
  amount_after numeric(14,2),
  currency text check (currency is null or currency ~ '^[A-Z]{3}$'),
  request_id uuid,
  created_at timestamptz not null default now()
);
create table private.workspace_memberships (
  workspace_id uuid not null,
  user_id uuid not null,
  role text not null,
  status text not null
);
create table private.workspace_invitations (
  id uuid primary key,
  workspace_id uuid not null,
  created_by uuid,
  revoked_by uuid,
  status text not null,
  email text,
  token_hash text
);

alter table public.workspace_audit_events enable row level security;
alter table public.workspace_audit_events force row level security;
alter table private.workspace_memberships enable row level security;
alter table private.workspace_memberships force row level security;
alter table private.workspace_invitations enable row level security;
alter table private.workspace_invitations force row level security;

create policy g22_audit_read_fixture on public.workspace_audit_events
  for select to authenticated using (false);
grant select on public.workspace_audit_events to authenticated;
revoke all on public.workspace_audit_events from anon;
revoke insert,update,delete on public.workspace_audit_events from authenticated;

create or replace function private.g22_membership_audit_fixture()
returns trigger language plpgsql security definer set search_path=''
as $fn$ begin return new; end $fn$;
create or replace function private.g22_invitation_audit_fixture()
returns trigger language plpgsql security definer set search_path=''
as $fn$ begin return new; end $fn$;

alter function private.g22_membership_audit_fixture() owner to g22_trusted_audit_owner;
alter function private.g22_invitation_audit_fixture() owner to g22_trusted_audit_owner;
revoke all on function private.g22_membership_audit_fixture() from public,anon,authenticated;
revoke all on function private.g22_invitation_audit_fixture() from public,anon,authenticated;

create trigger workspace_membership_audit_feed_insert
  after insert on private.workspace_memberships
  for each row execute function private.g22_membership_audit_fixture();
create trigger workspace_membership_audit_feed_update
  after update of role,status on private.workspace_memberships
  for each row execute function private.g22_membership_audit_fixture();
create trigger workspace_invitation_audit_feed_insert
  after insert on private.workspace_invitations
  for each row execute function private.g22_invitation_audit_fixture();
create trigger workspace_invitation_audit_feed_update
  after update of status on private.workspace_invitations
  for each row execute function private.g22_invitation_audit_fixture();

-- Negative control: a SECURITY DEFINER trigger function owned by a role that
-- does not BYPASSRLS and with a mutable/non-empty search_path must be detected.
create role g22_untrusted_audit_owner nologin;
create or replace function private.g22_unsafe_fixture()
returns trigger language plpgsql security definer set search_path='public'
as $fn$ begin return new; end $fn$;
alter function private.g22_unsafe_fixture() owner to g22_untrusted_audit_owner;
create trigger g22_unsafe_fixture_trigger
  after update of status on private.workspace_invitations
  for each row execute function private.g22_unsafe_fixture();

-- Run the exact G21 inspection over a fully populated catalog fixture.
\ir ../docs/sql/WORKSPACE-AUDIT-PRODUCER-PREFLIGHT-READONLY-G21.sql

do $assert$
declare
  v_count integer;
  v_safe_count integer;
  v_unsafe_detected boolean;
  v_feed_rls boolean;
  v_feed_force boolean;
begin
  select count(*) into v_count
  from (
    select t.tgname
    from pg_trigger t
    where not t.tgisinternal
      and t.tgrelid in (
        'private.workspace_memberships'::regclass,
        'private.workspace_invitations'::regclass
      )
      and t.tgname in (
        'workspace_membership_audit_feed_insert',
        'workspace_membership_audit_feed_update',
        'workspace_invitation_audit_feed_insert',
        'workspace_invitation_audit_feed_update'
      )
  ) expected;
  if v_count <> 4 then
    raise exception 'FAIL: expected four G20 producer triggers, found %',v_count;
  end if;

  select count(*) into v_safe_count
  from pg_trigger t
  join pg_proc p on p.oid=t.tgfoid
  join pg_roles r on r.oid=p.proowner
  where not t.tgisinternal
    and t.tgname in (
      'workspace_membership_audit_feed_insert',
      'workspace_membership_audit_feed_update',
      'workspace_invitation_audit_feed_insert',
      'workspace_invitation_audit_feed_update'
    )
    and p.prosecdef
    and r.rolbypassrls
    and coalesce(p.proconfig,array[]::text[]) @> array['search_path=""']::text[];
  if v_safe_count <> 4 then
    raise exception 'FAIL: safe producer function hardening mismatch; found % of 4',v_safe_count;
  end if;

  select exists (
    select 1
    from pg_trigger t
    join pg_proc p on p.oid=t.tgfoid
    join pg_roles r on r.oid=p.proowner
    where t.tgname='g22_unsafe_fixture_trigger'
      and p.prosecdef
      and not r.rolbypassrls
      and not (coalesce(p.proconfig,array[]::text[]) @> array['search_path=""']::text[])
  ) into v_unsafe_detected;
  if not v_unsafe_detected then
    raise exception 'FAIL: negative control did not expose unsafe owner/search_path';
  end if;

  select c.relrowsecurity,c.relforcerowsecurity
  into v_feed_rls,v_feed_force
  from pg_class c where c.oid='public.workspace_audit_events'::regclass;
  if not v_feed_rls or not v_feed_force then
    raise exception 'FAIL: fixture feed must have RLS and FORCE RLS';
  end if;

  if has_table_privilege('anon','public.workspace_audit_events','SELECT')
     or has_table_privilege('anon','public.workspace_audit_events','INSERT')
     or has_table_privilege('authenticated','public.workspace_audit_events','INSERT')
     or has_table_privilege('authenticated','public.workspace_audit_events','UPDATE')
     or has_table_privilege('authenticated','public.workspace_audit_events','DELETE') then
    raise exception 'FAIL: browser role has unexpected feed access';
  end if;

  if exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='workspace_audit_events'
      and column_name in ('email','token','token_hash','metadata','raw_body','notes')
  ) then
    raise exception 'FAIL: sensitive invitation/payload column leaked into feed fixture';
  end if;
end
$assert$;

rollback;
