-- G15 disposable PostgreSQL contract. Executes identity + lifecycle drafts only.
\set ON_ERROR_STOP on
begin;
create role authenticated nologin;
create role anon nologin;
create schema auth;
create schema private;
create schema extensions;
create extension pgcrypto with schema extensions;

create table auth.users (
  id uuid primary key,
  email text,
  email_confirmed_at timestamptz,
  raw_user_meta_data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create or replace function auth.uid()
returns uuid language sql stable set search_path=''
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;

create table public.profiles(id uuid primary key references auth.users(id) on delete cascade);
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path=''
as $$ begin insert into public.profiles values(new.id) on conflict do nothing; return new; end $$;
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();
create table public.directions(id uuid primary key,code text unique,name text);
grant select on public.directions to authenticated;

\ir ../docs/sql/WORKSPACE-IDENTITY-CORE-DRAFT.sql
\ir ../docs/sql/WORKSPACE-MEMBERSHIP-LIFECYCLE-G15-DRAFT.sql
\ir ../docs/sql/WORKSPACE-MEMBERSHIP-READ-API-G16-DRAFT.sql
\ir ../docs/sql/WORKSPACE-API-RATE-LIMIT-G18-DRAFT.sql

do $assert$
begin
  if not has_function_privilege('authenticated','public.list_workspace_members(uuid)','EXECUTE') then
    raise exception 'FAIL: authenticated role lacks member list RPC execute grant';
  end if;
  if has_function_privilege('anon','public.list_workspace_members(uuid)','EXECUTE') then
    raise exception 'FAIL: anon role can execute member list RPC';
  end if;
end
$assert$;

insert into auth.users(id,email,email_confirmed_at) values
('11111111-1111-4111-8111-111111111111','owner@example.test',now()),
('22222222-2222-4222-8222-222222222222','member@example.test',now()),
('33333333-3333-4333-8333-333333333333','admin@example.test',now()),
('44444444-4444-4444-8444-444444444444','unverified@example.test',null);

-- Owner creates an invitation. Compute the digest as the trusted fixture process;
-- the authenticated caller receives only the digest, never the extension schema.
select encode(extensions.digest(convert_to('a-secure-test-token-value-123456789','UTF8'),'sha256'),'hex') as token_hash \gset
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
select public.create_workspace_invitation(
  (select id from public.workspaces where owner_user_id=auth.uid()),
  'member@example.test','operator',
  :'token_hash',
  now()+interval '2 days'
);
reset role;

do $assert$
begin
  if (select count(*) from private.workspace_invitations where token_hash='a-secure-test-token-value-123456789')<>0 then
    raise exception 'FAIL: raw invitation token was stored';
  end if;
  if (select count(*) from private.workspace_membership_audit where action='invitation_created')<>1 then
    raise exception 'FAIL: invitation creation was not audited';
  end if;
end
$assert$;

-- Matching verified email redeems once and creates active membership.
set local role authenticated;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
select * from public.accept_workspace_invitation('a-secure-test-token-value-123456789');
reset role;

do $assert$
begin
  if not exists (
    select 1 from private.workspace_memberships
    where user_id='22222222-2222-4222-8222-222222222222'
      and role='operator' and status='active'
  ) then raise exception 'FAIL: verified invitee did not become active operator'; end if;
  if (select status from private.workspace_invitations limit 1)<>'accepted' then
    raise exception 'FAIL: invitation was not marked accepted'; end if;
  if (select count(*) from private.workspace_membership_audit where action='invitation_accepted')<>1 then
    raise exception 'FAIL: acceptance was not audited'; end if;
end
$assert$;

-- Owner/admin member directory is scoped to the requested workspace.
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $assert$
declare v_workspace uuid; v_count integer;
begin
  select id into v_workspace from public.workspaces where owner_user_id=auth.uid();
  select count(*) into v_count from public.list_workspace_members(v_workspace);
  if v_count <> 2 then raise exception 'FAIL: owner member directory returned unexpected count'; end if;
end
$assert$;
reset role;

-- Ordinary operator cannot read the member directory.
set local role authenticated;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
do $assert$
declare v_workspace uuid;
begin
  select workspace_id into v_workspace from public.get_my_workspace_memberships() where role='operator';
  begin
    perform * from public.list_workspace_members(v_workspace);
    raise exception 'FAIL: operator read member directory';
  exception when raise_exception then
    if sqlerrm='FAIL: operator read member directory' then raise; end if;
  end;
end
$assert$;
reset role;

-- Replay must fail.
set local role authenticated;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
do $assert$
begin
  begin
    perform * from public.accept_workspace_invitation('a-secure-test-token-value-123456789');
    raise exception 'FAIL: invitation replay succeeded';
  exception when raise_exception then
    if sqlerrm='FAIL: invitation replay succeeded' then raise; end if;
  end;
end
$assert$;
reset role;

-- Unverified email cannot accept even a valid token.
set local role authenticated;
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',true);
do $assert$
begin
  begin
    perform * from public.accept_workspace_invitation('a-secure-test-token-value-123456789');
    raise exception 'FAIL: unverified email accepted invitation';
  exception when raise_exception then
    if sqlerrm='FAIL: unverified email accepted invitation' then raise; end if;
  end;
end
$assert$;
reset role;

-- Owner cannot demote/suspend the final active owner. Run as migration owner
-- because browser roles have no direct privileges on the private membership table.
reset role;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $assert$
declare v_workspace uuid;
begin
  select id into v_workspace from public.workspaces where owner_user_id=auth.uid();
  begin
    update private.workspace_memberships set status='suspended'
    where workspace_id=v_workspace and user_id=auth.uid();
    raise exception 'FAIL: final owner was suspended';
  exception when raise_exception then
    if sqlerrm='FAIL: final owner was suspended' then raise; end if;
  end;
end
$assert$;

\ir workspace-api-rate-limit-g18-contract.sql

-- Audit rows cannot be edited or deleted by browser roles.
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $assert$
begin
  begin
    delete from private.workspace_membership_audit;
    raise exception 'FAIL: browser deleted membership audit';
  exception when insufficient_privilege then null;
  end;
end
$assert$;
reset role;
rollback;
