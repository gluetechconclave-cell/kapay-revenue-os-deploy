-- Isolated workspace audit read-policy contract. Ephemeral PostgreSQL only.
\set ON_ERROR_STOP on
begin;

create role authenticated nologin;
create role anon nologin;
create schema auth;
create schema private;

create or replace function auth.uid()
returns uuid language sql stable set search_path = ''
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;
grant usage on schema private to authenticated;

create table public.workspaces (
  id uuid primary key
);
create table private.workspace_memberships (
  workspace_id uuid not null references public.workspaces(id),
  user_id uuid not null,
  role text not null check (role in ('owner','admin','manager','operator','analyst','finance_viewer')),
  status text not null check (status in ('invited','active','suspended')),
  primary key (workspace_id,user_id)
);
alter table private.workspace_memberships enable row level security;
revoke all on private.workspace_memberships from public, anon, authenticated;

create or replace function private.can_read_workspace_audit(
  p_workspace_id uuid,
  p_event_domain text
)
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from private.workspace_memberships wm
    where wm.workspace_id=p_workspace_id
      and wm.user_id=(select auth.uid())
      and wm.status='active'
      and (
        wm.role in ('owner','admin')
        or (p_event_domain='operations' and wm.role in ('manager','analyst'))
        or (p_event_domain='finance' and wm.role='finance_viewer')
      )
  )
$$;
revoke all on function private.can_read_workspace_audit(uuid,text) from public,anon;
grant execute on function private.can_read_workspace_audit(uuid,text) to authenticated;

create table public.workspace_audit_events (
  id uuid primary key,
  workspace_id uuid not null references public.workspaces(id),
  actor_user_id uuid,
  subject_user_id uuid,
  event_domain text not null check (event_domain in ('operations','finance','security')),
  event_type text not null check (event_type in ('account.created', 'account.updated', 'contact.created', 'contact.updated', 'lead.created', 'lead.updated', 'opportunity.created', 'opportunity.updated', 'task.created', 'task.updated', 'activity.created', 'activity.updated', 'delivery_project.created', 'delivery_project.updated', 'touchpoint.created', 'affiliate_campaign.created', 'affiliate_campaign.updated', 'affiliate_conversion.recorded', 'commission.status_changed', 'payout.status_changed', 'expense.status_changed', 'member.invited', 'member.activated', 'member.role_changed', 'member.suspended', 'member.reactivated', 'data.exported')),
  entity_table text not null,
  entity_id uuid,
  status_before text,
  status_after text,
  amount_before numeric(14,2),
  amount_after numeric(14,2),
  currency text,
  request_id uuid,
  created_at timestamptz not null default now()
);
alter table public.workspace_audit_events enable row level security;
alter table public.workspace_audit_events force row level security;
create policy workspace_audit_events_read_scoped
  on public.workspace_audit_events for select to authenticated
  using ((select private.can_read_workspace_audit(workspace_id,event_domain)));
revoke all on public.workspace_audit_events from public,anon,authenticated;
grant select on public.workspace_audit_events to authenticated;

insert into public.workspaces values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into private.workspace_memberships values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','owner','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','22222222-2222-4222-8222-222222222222','manager','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','analyst','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','44444444-4444-4444-8444-444444444444','finance_viewer','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','55555555-5555-4555-8555-555555555555','operator','active'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','66666666-6666-4666-8666-666666666666','owner','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','77777777-7777-4777-8777-777777777777','manager','suspended');

insert into public.workspace_audit_events(
 id,workspace_id,actor_user_id,event_domain,event_type,entity_table,entity_id,
 status_before,status_after,amount_before,amount_after,currency
) values
 ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','22222222-2222-4222-8222-222222222222','operations','task.updated','tasks','20000000-0000-4000-8000-000000000001','open','done',null,null,null),
 ('10000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','finance','commission.status_changed','affiliate_commissions','20000000-0000-4000-8000-000000000002','pending','approved',100,100,'USD'),
 ('10000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','security','member.suspended','workspace_memberships','20000000-0000-4000-8000-000000000003','active','suspended',null,null,null),
 ('10000000-0000-4000-8000-000000000004','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','66666666-6666-4666-8666-666666666666','operations','task.updated','tasks','20000000-0000-4000-8000-000000000004','open','done',null,null,null);

-- Closed event taxonomy: reject unreviewed event types at the database boundary.
do $$
begin
  begin
    insert into public.workspace_audit_events(
      id,workspace_id,event_domain,event_type,entity_table
    ) values (
      '10000000-0000-4000-8000-000000000099',
      'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
      'operations','arbitrary.unreviewed','tasks'
    );
    raise exception 'FAIL: unreviewed event type was accepted';
  exception
    when check_violation then null;
  end;
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $$ begin
 if (select count(*) from public.workspace_audit_events) <> 3 then
  raise exception 'FAIL: owner did not see all and only own workspace events';
 end if;
 if exists (
   select 1 from public.workspace_audit_events
   where workspace_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
 ) then
  raise exception 'FAIL: workspace A owner saw workspace B audit event';
 end if;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
do $$ begin
 if (select count(*) from public.workspace_audit_events) <> 1 then
  raise exception 'FAIL: manager must see operations only';
 end if;
 if exists(select 1 from public.workspace_audit_events where event_domain <> 'operations') then
  raise exception 'FAIL: manager saw finance/security event';
 end if;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
do $$ begin
 if (select count(*) from public.workspace_audit_events) <> 1 then
  raise exception 'FAIL: analyst must see operations only';
 end if;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',true);
do $$ begin
 if (select count(*) from public.workspace_audit_events) <> 1 then
  raise exception 'FAIL: finance viewer must see finance only';
 end if;
 if exists(select 1 from public.workspace_audit_events where event_domain <> 'finance') then
  raise exception 'FAIL: finance viewer saw non-finance event';
 end if;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','55555555-5555-4555-8555-555555555555',true);
do $$ begin
 if (select count(*) from public.workspace_audit_events) <> 0 then
  raise exception 'FAIL: operator received audit visibility';
 end if;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','77777777-7777-4777-8777-777777777777',true);
do $$ begin
 if (select count(*) from public.workspace_audit_events) <> 0 then
  raise exception 'FAIL: suspended member received audit visibility';
 end if;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','66666666-6666-4666-8666-666666666666',true);
do $$ begin
 if (select count(*) from public.workspace_audit_events) <> 1 then
  raise exception 'FAIL: second workspace owner cannot see own event';
 end if;
end $$;
reset role;

do $$
begin
 if has_table_privilege('authenticated','public.workspace_audit_events','INSERT')
   or has_table_privilege('authenticated','public.workspace_audit_events','UPDATE')
   or has_table_privilege('authenticated','public.workspace_audit_events','DELETE') then
  raise exception 'FAIL: authenticated role has audit mutation privileges';
 end if;
end $$;

update private.workspace_memberships set status='suspended'
where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
  and user_id='22222222-2222-4222-8222-222222222222';
set local role authenticated;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
do $$ begin
 if (select count(*) from public.workspace_audit_events) <> 0 then
  raise exception 'FAIL: membership suspension did not take effect on the next query';
 end if;
 if exists (
   select 1 from public.workspace_audit_events
   where workspace_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
 ) then
  raise exception 'FAIL: suspended workspace A member saw workspace B events';
 end if;
end $$;
reset role;

rollback;
