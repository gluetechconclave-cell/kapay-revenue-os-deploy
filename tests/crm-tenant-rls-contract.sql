-- Isolated PostgreSQL contract for CRM workspace RLS.
-- Mirrors the reviewed identity helper contract; no production objects/data.
\set ON_ERROR_STOP on
begin;

create role authenticated nologin nobypassrls;
create schema auth;
create schema private;
create or replace function auth.uid()
returns uuid language sql stable set search_path = ''
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth, private to authenticated;
grant execute on function auth.uid() to authenticated;

create table private.workspace_memberships (
  workspace_id uuid not null,
  user_id uuid not null,
  role text not null,
  status text not null,
  primary key (workspace_id, user_id)
);
create function private.is_workspace_member(p_workspace_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from private.workspace_memberships wm
    where wm.workspace_id = p_workspace_id
      and wm.user_id = (select auth.uid())
      and wm.status = 'active'
  )
$$;
create function private.can_view_contact_pii(p_workspace_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $contact_pii$
  select exists (
    select 1 from private.workspace_memberships wm
    where wm.workspace_id = p_workspace_id
      and wm.user_id = (select auth.uid())
      and wm.status = 'active'
      and wm.role in ('owner', 'admin', 'manager', 'operator')
  )
$contact_pii$;
create function private.can_write_workspace(p_workspace_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from private.workspace_memberships wm
    where wm.workspace_id = p_workspace_id
      and wm.user_id = (select auth.uid())
      and wm.status = 'active'
      and wm.role in ('owner', 'admin', 'manager', 'operator')
  )
$$;
revoke all on function private.is_workspace_member(uuid) from public;
revoke all on function private.can_write_workspace(uuid) from public;
revoke all on function private.can_view_contact_pii(uuid) from public;
grant execute on function private.is_workspace_member(uuid) to authenticated;
grant execute on function private.can_write_workspace(uuid) to authenticated;
grant execute on function private.can_view_contact_pii(uuid) to authenticated;

create table private.platform_admins (user_id uuid primary key);
create function private.is_admin()
returns boolean language sql stable security definer set search_path = ''
as $function$
  select exists (select 1 from private.platform_admins where user_id = (select auth.uid()))
$function$;
revoke all on function private.is_admin() from public;
grant execute on function private.is_admin() to authenticated;

insert into private.workspace_memberships values
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','owner','active'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','22222222-2222-4222-8222-222222222222','owner','active'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','analyst','active'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','44444444-4444-4444-8444-444444444444','manager','active'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','55555555-5555-4555-8555-555555555555','finance_viewer','active');
insert into private.platform_admins values ('11111111-1111-4111-8111-111111111111');

do $setup$
declare t text;
begin
  foreach t in array array['accounts','contacts','leads','opportunities','tasks','activities','delivery_projects']
  loop
    execute format('create table public.%I (id integer primary key, workspace_id uuid not null, payload text)', t);
    execute format('insert into public.%I values (1, %L, %L), (2, %L, %L)', t,
      'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','workspace A',
      'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','workspace B');
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);

    -- Simulate the existing permissive policy boundary. Accounts/contacts
    -- retain their current platform-admin-only DELETE gate; other tables retain
    -- their legacy direction-editor DELETE gate (represented as true in this
    -- isolated model). New restrictive policies must intersect with these.
    if t in ('accounts','contacts') then
      execute format('create policy %I on public.%I as permissive for select to authenticated using (true)', t || '_legacy_select_contract', t);
      execute format('create policy %I on public.%I as permissive for insert to authenticated with check (true)', t || '_legacy_insert_contract', t);
      execute format('create policy %I on public.%I as permissive for update to authenticated using (true) with check (true)', t || '_legacy_update_contract', t);
      execute format('create policy %I on public.%I as permissive for delete to authenticated using ((select private.is_admin()))', t || '_legacy_admin_delete_contract', t);
    else
      execute format('create policy %I on public.%I as permissive for all to authenticated using (true) with check (true)', t || '_legacy_permissive_contract', t);
    end if;

    if t = 'contacts' then
      execute format('create policy %I on public.%I as restrictive for select to authenticated using ((select private.can_view_contact_pii(workspace_id)))', t || '_workspace_pii_select', t);
    else
      execute format('create policy %I on public.%I as restrictive for select to authenticated using ((select private.is_workspace_member(workspace_id)))', t || '_workspace_member_select', t);
    end if;
    execute format('create policy %I on public.%I as restrictive for insert to authenticated with check ((select private.can_write_workspace(workspace_id)))', t || '_workspace_writer_insert', t);
    execute format('create policy %I on public.%I as restrictive for update to authenticated using ((select private.can_write_workspace(workspace_id))) with check ((select private.can_write_workspace(workspace_id)))', t || '_workspace_writer_update', t);
    execute format('create policy %I on public.%I as restrictive for delete to authenticated using ((select private.can_write_workspace(workspace_id)))', t || '_workspace_writer_delete', t);
  end loop;
end
$setup$;

-- Membership A owner: sees only A, can CRUD A, cannot forge B on INSERT/UPDATE.
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $owner$
declare t text; n integer;
begin
  if current_setting('row_security') <> 'on' then raise exception 'FAIL: row_security is not enabled'; end if;
  if (select rolbypassrls from pg_roles where rolname=current_user) then raise exception 'FAIL: test role bypasses RLS'; end if;
  foreach t in array array['accounts','contacts','leads','opportunities','tasks','activities','delivery_projects']
  loop
    execute format('select count(*) from public.%I',t) into n;
    if n <> 1 then raise exception 'FAIL: % owner read boundary expected 1 got %',t,n; end if;
    execute format('insert into public.%I values (3, %L, %L)',t,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','owner insert');
    begin
      execute format('insert into public.%I values (4, %L, %L)',t,'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','forged insert');
      raise exception 'FAIL: % accepted cross-workspace insert',t;
    exception when insufficient_privilege then null; end;
    execute format('update public.%I set payload=%L where id=2',t,'cross update');
    execute format('select count(*) from public.%I where id=2 and payload=%L',t,'cross update') into n;
    if n <> 0 then raise exception 'FAIL: % cross-workspace update succeeded',t; end if;
    execute format('delete from public.%I where id=2',t);
    execute format('select count(*) from public.%I where id=2',t) into n;
    if n <> 0 then raise exception 'FAIL: % cross-workspace delete succeeded',t; end if;
    execute format('update public.%I set payload=%L where id=1',t,'owner update');
    execute format('select count(*) from public.%I where id=1 and payload=%L',t,'owner update') into n;
    if n <> 1 then raise exception 'FAIL: % same-workspace update failed',t; end if;
    execute format('delete from public.%I where id=3',t);
  end loop;
end
$owner$;
reset role;

-- Analyst: member SELECT only; write operations denied.
set local role authenticated;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
do $analyst$
declare t text; n integer;
begin
  foreach t in array array['accounts','contacts','leads','opportunities','tasks','activities','delivery_projects']
  loop
    execute format('select count(*) from public.%I',t) into n;
    if t = 'contacts' then
      if n <> 0 then raise exception 'FAIL: analyst must not read direct contact PII'; end if;
    elsif n <> 1 then
      raise exception 'FAIL: % analyst should read exactly workspace A',t;
    end if;
    begin
      execute format('insert into public.%I values (9, %L, %L)',t,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','analyst insert');
      raise exception 'FAIL: % analyst insert unexpectedly succeeded',t;
    exception when insufficient_privilege then null; end;
    execute format('update public.%I set payload=%L where id=1',t,'analyst update');
    execute format('select count(*) from public.%I where id=1 and payload=%L',t,'analyst update') into n;
    if n <> 0 then raise exception 'FAIL: % analyst update unexpectedly succeeded',t; end if;
    execute format('delete from public.%I where id=1',t);
    -- Contact rows are intentionally invisible to analysts, so their own
    -- SELECT cannot verify whether DELETE changed the underlying row.
    if t <> 'contacts' then
      execute format('select count(*) from public.%I where id=1',t) into n;
      if n <> 1 then raise exception 'FAIL: % analyst delete unexpectedly succeeded',t; end if;
    end if;
  end loop;
end
$analyst$;
reset role;

-- Verify the hidden contact row with the privileged contract runner, not as
-- the analyst whose SELECT policy deliberately masks it.
do $analyst_delete_check$
begin
  if (select count(*) from public.contacts where id=1) <> 1 then
    raise exception 'FAIL: analyst DELETE changed the hidden contact row';
  end if;
end
$analyst_delete_check$;

-- Finance viewers may read approved non-PII workspace tables but not direct contacts PII.
set local role authenticated;
select set_config('request.jwt.claim.sub','55555555-5555-4555-8555-555555555555',true);
do $finance_viewer$
declare n integer;
begin
  select count(*) into n from public.accounts;
  if n <> 1 then raise exception 'FAIL: finance_viewer should read workspace account summary'; end if;
  select count(*) into n from public.contacts;
  if n <> 0 then raise exception 'FAIL: finance_viewer must not read direct contact PII'; end if;
end
$finance_viewer$;
reset role;

-- Manager can write within A but cannot write to B.
set local role authenticated;
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',true);
do $manager$
declare t text; n integer;
begin
  foreach t in array array['accounts','contacts','leads','opportunities','tasks','activities','delivery_projects']
  loop
    execute format('insert into public.%I values (10, %L, %L)',t,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','manager insert');
    begin
      execute format('update public.%I set workspace_id=%L where id=1',t,'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
      raise exception 'FAIL: % manager moved row to another workspace',t;
    exception when insufficient_privilege then null; end;
    execute format('select count(*) from public.%I where id=1 and workspace_id=%L',t,'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb') into n;
    if n <> 0 then raise exception 'FAIL: % manager changed tenant ownership',t; end if;
    if t in ('accounts','contacts') then
      execute format('delete from public.%I where id=1',t);
      execute format('select count(*) from public.%I where id=1',t) into n;
      if n <> 1 then raise exception 'FAIL: % manager bypassed legacy platform-admin delete gate',t; end if;
    end if;
  end loop;
end
$manager$;
reset role;

-- Revocation/suspension is effective immediately on the next statement.
update private.workspace_memberships
set status='suspended'
where user_id='33333333-3333-4333-8333-333333333333'
  and workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
set local role authenticated;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
do $revoked$
declare t text; n integer;
begin
  foreach t in array array['accounts','contacts','leads','opportunities','tasks','activities','delivery_projects']
  loop
    execute format('select count(*) from public.%I',t) into n;
    if n <> 0 then raise exception 'FAIL: % suspended member still has access',t; end if;
  end loop;
end
$revoked$;
reset role;

rollback;
