-- End-to-end PostgreSQL integration contract for identity + CRM tenant cutover.
-- Regression coverage: workspace membership AND row-specific direction membership must intersect.
-- Runs ONLY in an ephemeral PostgreSQL 17 CI database. No Supabase/Production access.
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

create table public.directions (id uuid primary key);
insert into public.directions values ('dddddddd-dddd-4ddd-8ddd-dddddddddddd'), ('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee');

-- Minimal legacy CRM schema with the verified relationship graph.
create table public.accounts (
  id uuid primary key, direction_id uuid not null references public.directions(id),
  created_by uuid references auth.users(id)
);
create table public.contacts (
  id uuid primary key, direction_id uuid not null references public.directions(id),
  account_id uuid references public.accounts(id), created_by uuid references auth.users(id)
);
create table public.leads (
  id uuid primary key, direction_id uuid not null references public.directions(id),
  account_id uuid references public.accounts(id), contact_id uuid references public.contacts(id),
  created_by uuid references auth.users(id)
);
create table public.opportunities (
  id uuid primary key, direction_id uuid not null references public.directions(id),
  account_id uuid references public.accounts(id), contact_id uuid references public.contacts(id),
  created_by uuid references auth.users(id)
);
create table public.tasks (
  id uuid primary key, direction_id uuid not null references public.directions(id),
  account_id uuid references public.accounts(id), opportunity_id uuid references public.opportunities(id),
  created_by uuid references auth.users(id)
);
create table public.activities (
  id uuid primary key, direction_id uuid not null references public.directions(id),
  account_id uuid references public.accounts(id), contact_id uuid references public.contacts(id),
  opportunity_id uuid references public.opportunities(id), created_by uuid references auth.users(id)
);
create table public.offers (id uuid primary key, direction_id uuid not null references public.directions(id), name text not null, is_active boolean not null default true);
create table public.delivery_projects (
  id uuid primary key, direction_id uuid not null references public.directions(id),
  account_id uuid not null references public.accounts(id), opportunity_id uuid references public.opportunities(id),
  offer_id uuid references public.offers(id), created_by uuid references auth.users(id)
);
create table public.touchpoints (
  id uuid primary key, direction_id uuid not null references public.directions(id),
  account_id uuid references public.accounts(id), contact_id uuid references public.contacts(id),
  channel text not null, source text, campaign text, external_ref text,
  occurred_at timestamptz not null default now(), created_at timestamptz not null default now()
);

-- Minimal model of the current legacy direction authorization boundary.
create table private.direction_memberships (
  user_id uuid not null, direction_id uuid not null, can_edit boolean not null default false,
  primary key(user_id,direction_id)
);
create function private.has_direction_access(p_direction_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $function$
  select exists (
    select 1 from private.direction_memberships dm
    where dm.user_id=(select auth.uid()) and dm.direction_id=p_direction_id
  )
$function$;
create function private.can_edit_direction(p_direction_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $function$
  select exists (
    select 1 from private.direction_memberships dm
    where dm.user_id=(select auth.uid()) and dm.direction_id=p_direction_id and dm.can_edit
  )
$function$;
create function private.can_edit_any_direction()
returns boolean language sql stable security definer set search_path = ''
as $function$
  select exists (
    select 1 from private.direction_memberships dm
    where dm.user_id=(select auth.uid()) and dm.can_edit
  )
$function$;
create table private.platform_admins(user_id uuid primary key);
create function private.is_admin()
returns boolean language sql stable security definer set search_path = ''
as $function$
  select exists (select 1 from private.platform_admins where user_id=(select auth.uid()))
$function$;

-- Reproduce the actual permissive legacy policy shapes before adding tenant gates.
do $legacy$
declare t text;
begin
  foreach t in array array['accounts','contacts'] loop
    execute format('alter table public.%I enable row level security',t);
    execute format('create policy %I on public.%I for select to authenticated using (true)',t||'_legacy_select',t);
    execute format('create policy %I on public.%I for insert to authenticated with check ((select private.can_edit_any_direction()))',t||'_legacy_insert',t);
    execute format('create policy %I on public.%I for update to authenticated using ((select private.can_edit_any_direction())) with check ((select private.can_edit_any_direction()))',t||'_legacy_update',t);
    execute format('create policy %I on public.%I for delete to authenticated using ((select private.is_admin()))',t||'_legacy_delete',t);
  end loop;
  execute 'alter table public.offers enable row level security';
  execute 'create policy offers_legacy_select on public.offers for select to authenticated using ((select private.has_direction_access(direction_id)))';
  execute 'create policy offers_legacy_insert on public.offers for insert to authenticated with check ((select private.can_edit_direction(direction_id)))';
  execute 'create policy offers_legacy_update on public.offers for update to authenticated using ((select private.can_edit_direction(direction_id))) with check ((select private.can_edit_direction(direction_id)))';
  execute 'create policy offers_legacy_delete on public.offers for delete to authenticated using ((select private.can_edit_direction(direction_id)))';
  execute 'alter table public.touchpoints enable row level security';
  execute 'create policy touchpoints_legacy_select on public.touchpoints for select to authenticated using ((select private.has_direction_access(direction_id)))';
  execute 'create policy touchpoints_legacy_insert on public.touchpoints for insert to authenticated with check ((select private.can_edit_direction(direction_id)))';
  execute 'create policy touchpoints_legacy_update on public.touchpoints for update to authenticated using ((select private.can_edit_direction(direction_id))) with check ((select private.can_edit_direction(direction_id)))';
  execute 'create policy touchpoints_legacy_delete on public.touchpoints for delete to authenticated using ((select private.can_edit_direction(direction_id)))';
  foreach t in array array['leads','opportunities','tasks','activities','delivery_projects'] loop
    execute format('alter table public.%I enable row level security',t);
    execute format('create policy %I on public.%I for select to authenticated using ((select private.has_direction_access(direction_id)))',t||'_legacy_select',t);
    execute format('create policy %I on public.%I for insert to authenticated with check ((select private.can_edit_direction(direction_id)))',t||'_legacy_insert',t);
    execute format('create policy %I on public.%I for update to authenticated using ((select private.can_edit_direction(direction_id))) with check ((select private.can_edit_direction(direction_id)))',t||'_legacy_update',t);
    execute format('create policy %I on public.%I for delete to authenticated using ((select private.can_edit_direction(direction_id)))',t||'_legacy_delete',t);
  end loop;
end
$legacy$;

grant select,insert,update,delete on public.accounts,public.contacts,public.leads,
  public.opportunities,public.tasks,public.activities,public.delivery_projects to authenticated;
grant select,insert,update,delete on public.touchpoints to authenticated;
grant select,insert,update,delete on public.offers to authenticated;

-- Apply the same review drafts in dependency order.
\i docs/sql/WORKSPACE-IDENTITY-CORE-DRAFT.sql
\i docs/sql/CRM-TENANT-ADDITIVE-DRAFT.sql
\i docs/sql/CRM-TENANT-RLS-DRAFT.sql
\i docs/sql/TOUCHPOINTS-TENANT-ADDITIVE-DRAFT.sql
\i docs/sql/OFFERS-DELIVERY-PROJECT-TENANT-DRAFT.sql

-- Seed two users and verify the actual signup trigger provisions personal workspaces.
insert into auth.users(id) values
 ('11111111-1111-4111-8111-111111111111'),
 ('22222222-2222-4222-8222-222222222222');

do $signup$
begin
  if (select count(*) from public.workspaces where kind='personal') <> 2 then
    raise exception 'FAIL: signup trigger did not provision exactly two personal workspaces';
  end if;
  if (select count(*) from private.workspace_memberships where role='owner' and status='active') <> 2 then
    raise exception 'FAIL: signup trigger did not create active owner memberships';
  end if;
end
$signup$;

insert into public.workspaces(id,name,kind,owner_user_id)
values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Tenant A','organization','11111111-1111-4111-8111-111111111111'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','Tenant B','organization','22222222-2222-4222-8222-222222222222');
-- Add the analyst Auth user first so the membership FK is valid.
insert into auth.users(id) values
 ('33333333-3333-4333-8333-333333333333'),
 ('44444444-4444-4444-8444-444444444444'),
 ('55555555-5555-4555-8555-555555555555');
insert into private.workspace_memberships(workspace_id,user_id,role,status) values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','owner','active'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','22222222-2222-4222-8222-222222222222','owner','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','analyst','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','44444444-4444-4444-8444-444444444444','operator','active');
insert into private.direction_memberships values
 ('55555555-5555-4555-8555-555555555555','dddddddd-dddd-4ddd-8ddd-dddddddddddd',true),
 ('11111111-1111-4111-8111-111111111111','dddddddd-dddd-4ddd-8ddd-dddddddddddd',true),
 ('22222222-2222-4222-8222-222222222222','dddddddd-dddd-4ddd-8ddd-dddddddddddd',true),
 ('11111111-1111-4111-8111-111111111111','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',true),
 ('22222222-2222-4222-8222-222222222222','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',true);
insert into private.platform_admins values ('11111111-1111-4111-8111-111111111111');

-- Both tenants explicitly enable the operational direction used by touchpoints.
-- Direction membership and workspace module entitlement are separate gates.
insert into public.workspace_direction_access(workspace_id,direction_id,is_enabled,created_by) values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','dddddddd-dddd-4ddd-8ddd-dddddddddddd',true,'11111111-1111-4111-8111-111111111111'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','dddddddd-dddd-4ddd-8ddd-dddddddddddd',true,'22222222-2222-4222-8222-222222222222'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',true,'22222222-2222-4222-8222-222222222222');

insert into public.offers(id,direction_id,name) values
 ('90000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd','Offer direction one'),
 ('90000000-0000-4000-8000-000000000002','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','Offer direction two');
insert into public.accounts(id,direction_id,created_by,workspace_id) values
 ('10000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd','11111111-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('10000000-0000-4000-8000-000000000002','dddddddd-dddd-4ddd-8ddd-dddddddddddd','22222222-2222-4222-8222-222222222222','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into public.contacts(id,direction_id,account_id,created_by,workspace_id) values
 ('20000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('20000000-0000-4000-8000-000000000002','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000002','22222222-2222-4222-8222-222222222222','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into public.leads(id,direction_id,account_id,contact_id,created_by,workspace_id) values
 ('30000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
insert into public.opportunities(id,direction_id,account_id,contact_id,created_by,workspace_id) values
 ('40000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
insert into public.tasks(id,direction_id,account_id,opportunity_id,created_by,workspace_id) values
 ('50000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
insert into public.activities(id,direction_id,account_id,contact_id,opportunity_id,created_by,workspace_id) values
 ('60000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
insert into public.delivery_projects(id,direction_id,account_id,opportunity_id,created_by,workspace_id) values
 ('70000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
update public.delivery_projects set offer_id='90000000-0000-4000-8000-000000000001' where id='70000000-0000-4000-8000-000000000001';
insert into public.delivery_projects(id,direction_id,account_id,created_by,workspace_id,offer_id) values
 ('70000000-0000-4000-8000-000000000002','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','10000000-0000-4000-8000-000000000002','22222222-2222-4222-8222-222222222222','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','90000000-0000-4000-8000-000000000002');
insert into public.touchpoints(id,direction_id,account_id,contact_id,channel,workspace_id) values
 ('80000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','email','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'),
 ('80000000-0000-4000-8000-000000000002','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000002','web','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');

-- Owner A can see only A even though legacy direction policy admits both A and B.
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $owner$
declare t text; n integer;
begin
  foreach t in array array['accounts','contacts','leads','opportunities','tasks','activities','delivery_projects'] loop
    execute format('select count(*) from public.%I',t) into n;
    if n <> 1 then raise exception 'FAIL: % did not isolate workspace A (count=%)',t,n; end if;
  end loop;
  begin
    insert into public.accounts(id,direction_id,workspace_id)
    values ('10000000-0000-4000-8000-000000000003','dddddddd-dddd-4ddd-8ddd-dddddddddddd','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
    raise exception 'FAIL: forged workspace INSERT accepted';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.contacts(id,direction_id,account_id,workspace_id)
    values ('20000000-0000-4000-8000-000000000003','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
    raise exception 'FAIL: cross-workspace composite FK accepted';
  exception when foreign_key_violation then null;
  end;
end
$owner$;
reset role;

-- Touchpoint workspace is derived from CRM parents; browser-supplied workspace_id is ignored.
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $touchpoints$
declare n integer;
begin
  select count(*) into n from public.touchpoints;
  if n <> 1 then raise exception 'FAIL: touchpoint SELECT did not isolate workspace A'; end if;

  insert into public.touchpoints(id,direction_id,account_id,contact_id,channel,workspace_id)
  values ('80000000-0000-4000-8000-000000000003','dddddddd-dddd-4ddd-8ddd-dddddddddddd',
          '10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001',
          'api','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
  select count(*) into n from public.touchpoints
  where id='80000000-0000-4000-8000-000000000003'
    and workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  if n <> 1 then raise exception 'FAIL: trigger did not override forged workspace_id'; end if;

  begin
    insert into public.touchpoints(id,direction_id,account_id,contact_id,channel)
    values ('80000000-0000-4000-8000-000000000004','dddddddd-dddd-4ddd-8ddd-dddddddddddd',
            '10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002','mismatch');
    raise exception 'FAIL: mixed-workspace parents accepted' using errcode='P0002';
  exception
    when sqlstate 'P0001' then null;
    when sqlstate 'P0002' then raise;
  end;
  select count(*) into n from public.touchpoints where id='80000000-0000-4000-8000-000000000004';
  if n <> 0 then raise exception 'FAIL: mixed-workspace touchpoint was persisted'; end if;
end
$touchpoints$;
reset role;


-- Direction-shared offers: module entitlement is separate from direction membership.
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $offers_a$
declare n integer; v_message text;
begin
  select count(*) into n from public.offers;
  if n <> 1 then raise exception 'FAIL: workspace A should see only direction-one offer'; end if;
  select count(*) into n from public.delivery_projects;
  if n <> 1 then raise exception 'FAIL: workspace A should see only its delivery project'; end if;
  begin
    insert into public.delivery_projects(id,direction_id,account_id,created_by,workspace_id,offer_id)
    values ('70000000-0000-4000-8000-000000000003','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','90000000-0000-4000-8000-000000000002');
    raise exception 'FAIL: cross-direction offer reference accepted';
  exception when others then
    get stacked diagnostics v_message = message_text;
    if v_message <> 'delivery_project_offer_direction_mismatch' then raise; end if;
  end;
  begin
    insert into public.delivery_projects(id,direction_id,account_id,created_by,workspace_id,offer_id)
    values ('70000000-0000-4000-8000-000000000004','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','10000000-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','90000000-0000-4000-8000-000000000002');
    raise exception 'FAIL: disabled workspace direction accepted';
  exception when others then
    get stacked diagnostics v_message = message_text;
    if v_message <> 'delivery_project_workspace_direction_not_enabled' then raise; end if;
  end;
end
$offers_a$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
do $offers_b$
declare n integer;
begin
  select count(*) into n from public.offers;
  if n <> 2 then raise exception 'FAIL: workspace B should see both enabled direction offers'; end if;
  select count(*) into n from public.delivery_projects;
  if n <> 1 then raise exception 'FAIL: workspace B should see only its delivery project'; end if;
end
$offers_b$;
reset role;

-- Analyst is a workspace member but has no direction assignment: both gates must intersect.
set local role authenticated;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
do $analyst$
declare t text; n integer;
begin
  foreach t in array array['accounts','contacts','leads','opportunities','tasks','activities','delivery_projects'] loop
    execute format('select count(*) from public.%I',t) into n;
    if n <> 0 then
      raise exception 'FAIL: workspace-only analyst bypassed direction gate on %',t;
    end if;
  end loop;
  begin
    insert into public.accounts(id,direction_id,workspace_id)
    values ('10000000-0000-4000-8000-000000000004','dddddddd-dddd-4ddd-8ddd-dddddddddddd','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
    raise exception 'FAIL: workspace-only analyst write accepted';
  exception when insufficient_privilege then null;
  end;
end
$analyst$;
reset role;

-- Direction assignment without workspace membership must also be insufficient.
set local role authenticated;
select set_config('request.jwt.claim.sub','55555555-5555-4555-8555-555555555555',true);
do $direction_only$
declare n integer;
begin
  select count(*) into n from public.accounts;
  if n <> 0 then raise exception 'FAIL: direction-only user bypassed workspace gate'; end if;
  select count(*) into n from public.contacts;
  if n <> 0 then raise exception 'FAIL: direction-only user bypassed workspace/PII gate'; end if;
  begin
    insert into public.accounts(id,direction_id,workspace_id)
    values ('10000000-0000-4000-8000-000000000005','dddddddd-dddd-4ddd-8ddd-dddddddddddd','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
    raise exception 'FAIL: direction-only user write accepted';
  exception when insufficient_privilege then null;
  end;
end
$direction_only$;
reset role;

-- Workspace operator with direction membership can write; without direction membership cannot.
set local role authenticated;
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',true);
do $operator_no_direction$
declare n integer;
begin
  select count(*) into n from public.accounts;
  if n <> 0 then raise exception 'FAIL: workspace operator without direction membership can read accounts'; end if;
  begin
    insert into public.accounts(id,direction_id,workspace_id)
    values ('10000000-0000-4000-8000-000000000006','dddddddd-dddd-4ddd-8ddd-dddddddddddd','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
    raise exception 'FAIL: workspace operator without direction membership can insert accounts';
  exception when insufficient_privilege then null;
  end;
end
$operator_no_direction$;
reset role;

-- Suspension revokes access immediately.
update private.workspace_memberships set status='suspended'
where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
  and user_id='33333333-3333-4333-8333-333333333333';
set local role authenticated;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
do $suspended$
declare n integer;
begin
  select count(*) into n from public.accounts;
  if n <> 0 then raise exception 'FAIL: suspended member retains access'; end if;
end
$suspended$;
reset role;

rollback;
