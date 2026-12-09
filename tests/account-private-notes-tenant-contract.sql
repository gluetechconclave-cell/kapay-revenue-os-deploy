-- Account private-notes RLS contract. Ephemeral PostgreSQL 17 only.
\set ON_ERROR_STOP on
begin;

create role anon nologin nobypassrls;
create role authenticated nologin nobypassrls;
create schema auth;
create schema private;
create table auth.users (id uuid primary key);
create or replace function auth.uid()
returns uuid language sql stable set search_path = ''
as $function$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$function$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;
grant usage on schema private to authenticated;

create table public.workspaces (id uuid primary key);
create table private.workspace_memberships (
  workspace_id uuid not null references public.workspaces(id),
  user_id uuid not null references auth.users(id),
  role text not null,
  status text not null,
  primary key(workspace_id,user_id)
);
create table public.accounts (
  id uuid primary key,
  workspace_id uuid not null references public.workspaces(id),
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index accounts_workspace_id_id_uidx on public.accounts(workspace_id,id);

insert into public.workspaces values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');

insert into auth.users values
  ('11111111-1111-4111-8111-111111111111'), -- owner
  ('22222222-2222-4222-8222-222222222222'), -- analyst
  ('33333333-3333-4333-8333-333333333333'), -- finance viewer
  ('44444444-4444-4444-8444-444444444444'), -- suspended operator
  ('55555555-5555-4555-8555-555555555555'); -- other workspace owner

insert into private.workspace_memberships values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','owner','active'),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','22222222-2222-4222-8222-222222222222','analyst','active'),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','finance_viewer','active'),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','44444444-4444-4444-8444-444444444444','operator','suspended'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','55555555-5555-4555-8555-555555555555','owner','active');

insert into public.accounts(id,workspace_id,notes) values
  ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','restricted account note A'),
  ('10000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','restricted account note B'),
  ('10000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',null),
  ('10000000-0000-4000-8000-000000000004','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',null);

-- Apply the exact review draft in the isolated contract database.
\i docs/sql/ACCOUNT-PRIVATE-NOTES-TENANT-DRAFT.sql

set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $owner_read$
declare n integer;
begin
  select count(*) into n from public.account_private_notes;
  if n <> 1 then raise exception 'FAIL: owner should read only own workspace private note'; end if;
end
$owner_read$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
do $analyst_denied$
declare n integer;
begin
  select count(*) into n from public.account_private_notes;
  if n <> 0 then raise exception 'FAIL: analyst can read private account notes'; end if;
  begin
    insert into public.account_private_notes(account_id,workspace_id,notes)
    values ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','forbidden');
    raise exception 'FAIL: analyst can write private account notes';
  exception when insufficient_privilege then null;
  end;
end
$analyst_denied$;
update public.account_private_notes set notes='analyst overwrite'
where account_id='10000000-0000-4000-8000-000000000001';
delete from public.account_private_notes
where account_id='10000000-0000-4000-8000-000000000001';
reset role;
do $analyst_write_denied$
declare v_notes text;
begin
  select notes into v_notes from public.account_private_notes
  where account_id='10000000-0000-4000-8000-000000000001';
  if v_notes <> 'restricted account note A' then
    raise exception 'FAIL: analyst modified or deleted private account note';
  end if;
end
$analyst_write_denied$;

set local role authenticated;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
do $finance_denied$
declare n integer;
begin
  select count(*) into n from public.account_private_notes;
  if n <> 0 then raise exception 'FAIL: finance_viewer can read private account notes'; end if;
  begin
    insert into public.account_private_notes(account_id,workspace_id,notes)
    values ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','forbidden');
    raise exception 'FAIL: finance_viewer can write private account notes';
  exception when insufficient_privilege then null;
  end;
end
$finance_denied$;
update public.account_private_notes set notes='finance overwrite'
where account_id='10000000-0000-4000-8000-000000000001';
delete from public.account_private_notes
where account_id='10000000-0000-4000-8000-000000000001';
reset role;
do $finance_write_denied$
declare v_notes text;
begin
  select notes into v_notes from public.account_private_notes
  where account_id='10000000-0000-4000-8000-000000000001';
  if v_notes <> 'restricted account note A' then
    raise exception 'FAIL: finance_viewer modified or deleted private account note';
  end if;
end
$finance_write_denied$;

set local role authenticated;
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',true);
do $suspended_denied$
declare n integer;
begin
  select count(*) into n from public.account_private_notes;
  if n <> 0 then raise exception 'FAIL: suspended member can read private account notes'; end if;
end
$suspended_denied$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','55555555-5555-4555-8555-555555555555',true);
do $cross_workspace_denied$
declare own_count integer; foreign_count integer;
begin
  select count(*) into own_count from public.account_private_notes
  where account_id='10000000-0000-4000-8000-000000000002';
  select count(*) into foreign_count from public.account_private_notes
  where account_id='10000000-0000-4000-8000-000000000001';
  if own_count <> 1 or foreign_count <> 0 then
    raise exception 'FAIL: workspace B must see its own note only (own=%, foreign=%)', own_count, foreign_count;
  end if;
end
$cross_workspace_denied$;
reset role;

-- Anonymous role has no SQL privilege, independently of RLS.
do $anon_privilege$
begin
  if has_table_privilege('anon','public.account_private_notes','SELECT') then
    raise exception 'FAIL: anon has SELECT privilege on private notes';
  end if;
end
$anon_privilege$;

-- A writer may add/update/delete only within the authorized workspace.
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
insert into public.account_private_notes(account_id,workspace_id,notes)
values ('10000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','writer note');
update public.account_private_notes set notes='updated writer note'
where account_id='10000000-0000-4000-8000-000000000003';
delete from public.account_private_notes
where account_id='10000000-0000-4000-8000-000000000003';
reset role;

-- Composite FK rejects a forged workspace/account pairing.
do $cross_workspace_fk$
begin
  begin
    insert into public.account_private_notes(account_id,workspace_id,notes)
    values ('10000000-0000-4000-8000-000000000004','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','forged parent');
    raise exception 'FAIL: cross-workspace account/private-note relation accepted';
  exception when foreign_key_violation then null;
  end;
end
$cross_workspace_fk$;

-- Source notes remain untouched by the backfill draft.
do $legacy_preserved$
declare n integer;
begin
  select count(*) into n from public.accounts where notes is not null;
  if n <> 2 then raise exception 'FAIL: backfill draft modified legacy account notes'; end if;
end
$legacy_preserved$;

rollback;
