-- Disposable contract for touchpoint tenant derivation and direction entitlement.
-- Mirrors the ownership rules in docs/sql/TOUCHPOINTS-TENANT-ADDITIVE-DRAFT.sql.
\set ON_ERROR_STOP on
begin;

create schema private;
create table public.workspaces(id uuid primary key);
create table public.workspace_direction_access(
  workspace_id uuid not null references public.workspaces(id),
  direction_id uuid not null,
  is_enabled boolean not null default true,
  primary key(workspace_id,direction_id)
);
create table public.accounts(id uuid primary key, workspace_id uuid not null);
create table public.contacts(id uuid primary key, workspace_id uuid not null);
create table public.touchpoints(
  id integer generated always as identity primary key,
  workspace_id uuid,
  account_id uuid,
  contact_id uuid,
  direction_id uuid not null,
  payload text
);

insert into public.workspaces values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into public.workspace_direction_access values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001',true),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000002',false);
insert into public.accounts values
 ('20000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('20000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into public.contacts values
 ('30000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('30000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');

create or replace function private.derive_touchpoint_workspace()
returns trigger language plpgsql security definer set search_path = ''
as $function$
declare
  v_account_workspace uuid;
  v_contact_workspace uuid;
begin
  if new.account_id is null and new.contact_id is null then
    raise exception 'touchpoint_requires_workspace_parent';
  end if;
  if new.account_id is not null then
    select a.workspace_id into v_account_workspace from public.accounts a where a.id=new.account_id;
    if not found or v_account_workspace is null then raise exception 'touchpoint_account_workspace_unresolved'; end if;
  end if;
  if new.contact_id is not null then
    select c.workspace_id into v_contact_workspace from public.contacts c where c.id=new.contact_id;
    if not found or v_contact_workspace is null then raise exception 'touchpoint_contact_workspace_unresolved'; end if;
  end if;
  if v_account_workspace is not null and v_contact_workspace is not null
     and v_account_workspace is distinct from v_contact_workspace then
    raise exception 'touchpoint_parent_workspace_mismatch';
  end if;
  new.workspace_id := coalesce(v_account_workspace,v_contact_workspace);
  if not exists (
    select 1 from public.workspace_direction_access wda
    where wda.workspace_id=new.workspace_id
      and wda.direction_id=new.direction_id
      and wda.is_enabled=true
  ) then raise exception 'touchpoint_workspace_direction_not_enabled'; end if;
  return new;
end;
$function$;

create trigger touchpoints_derive_workspace
before insert or update of account_id,contact_id,workspace_id,direction_id
on public.touchpoints for each row
execute function private.derive_touchpoint_workspace();

-- Forged client workspace_id is overwritten by the verified parent.
insert into public.touchpoints(workspace_id,account_id,direction_id,payload)
values ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
        '20000000-0000-4000-8000-000000000001',
        '10000000-0000-4000-8000-000000000001','valid');
do $test$
begin
  if (select workspace_id from public.touchpoints where id=1)
     <> 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'::uuid then
    raise exception 'FAIL: client workspace_id was trusted instead of parent-derived scope';
  end if;
end
$test$;

-- Mixed account/contact parents must fail.
do $test$
begin
  begin
    insert into public.touchpoints(account_id,contact_id,direction_id)
    values ('20000000-0000-4000-8000-000000000001',
            '30000000-0000-4000-8000-000000000002',
            '10000000-0000-4000-8000-000000000001');
    raise exception 'FAIL: mixed workspace parents unexpectedly accepted';
  exception when raise_exception then
    if sqlerrm = 'FAIL: mixed workspace parents unexpectedly accepted' then raise; end if;
    if sqlerrm <> 'touchpoint_parent_workspace_mismatch' then raise; end if;
  end;
end
$test$;

-- A direction not enabled for the derived workspace must fail on INSERT.
do $test$
begin
  begin
    insert into public.touchpoints(account_id,direction_id)
    values ('20000000-0000-4000-8000-000000000001',
            '10000000-0000-4000-8000-000000000002');
    raise exception 'FAIL: disabled workspace direction unexpectedly accepted';
  exception when raise_exception then
    if sqlerrm = 'FAIL: disabled workspace direction unexpectedly accepted' then raise; end if;
    if sqlerrm <> 'touchpoint_workspace_direction_not_enabled' then raise; end if;
  end;
end
$test$;

-- Direction changes are revalidated by the trigger, not only parent changes.
do $test$
begin
  begin
    update public.touchpoints set direction_id='10000000-0000-4000-8000-000000000002' where id=1;
    raise exception 'FAIL: direction change to disabled module unexpectedly accepted';
  exception when raise_exception then
    if sqlerrm = 'FAIL: direction change to disabled module unexpectedly accepted' then raise; end if;
    if sqlerrm <> 'touchpoint_workspace_direction_not_enabled' then raise; end if;
  end;
end
$test$;

-- At least one workspace-bearing parent is mandatory.
do $test$
begin
  begin
    insert into public.touchpoints(direction_id)
    values ('10000000-0000-4000-8000-000000000001');
    raise exception 'FAIL: parentless touchpoint unexpectedly accepted';
  exception when raise_exception then
    if sqlerrm = 'FAIL: parentless touchpoint unexpectedly accepted' then raise; end if;
    if sqlerrm <> 'touchpoint_requires_workspace_parent' then raise; end if;
  end;
end
$test$;

rollback;
