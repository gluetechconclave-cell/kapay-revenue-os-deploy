-- Isolated contract for docs/sql/FINANCE-AUDIT-TRIGGER-DRAFT.sql.
-- Runs only against ephemeral PostgreSQL in GitHub Actions; never Production.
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

create table public.audit_log (
  id bigint generated always as identity primary key,
  direction_id uuid,
  actor_id uuid,
  entity_table text not null,
  entity_id uuid,
  action text not null,
  changed_at timestamptz not null default now(),
  metadata jsonb not null default '{}'::jsonb
);
alter table public.audit_log enable row level security;

create or replace function private.is_admin()
returns boolean language sql stable set search_path = ''
as $$ select coalesce(current_setting('request.jwt.claim.admin', true), 'false') = 'true' $$;
grant usage on schema private to authenticated;
grant execute on function private.is_admin() to authenticated;
create policy audit_log_admin_read on public.audit_log
  for select to authenticated using (private.is_admin());
grant select, insert, update, delete on public.audit_log to authenticated;
grant usage, select on sequence public.audit_log_id_seq to authenticated;

create table public.affiliate_commissions (
  id uuid primary key,
  direction_id uuid,
  status text,
  amount numeric(14,2),
  currency text,
  expected_payout_at timestamptz,
  paid_at timestamptz,
  payout_id uuid,
  notes text
);
create table public.affiliate_payouts (
  id uuid primary key,
  direction_id uuid,
  status text,
  amount numeric(14,2),
  currency text,
  requested_at timestamptz,
  paid_at timestamptz,
  payment_method_details text
);
grant insert, update, delete on public.affiliate_commissions, public.affiliate_payouts to authenticated;
grant select (id) on public.affiliate_commissions, public.affiliate_payouts to authenticated;

\ir ../docs/sql/FINANCE-AUDIT-TRIGGER-DRAFT.sql

set local role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-4111-8111-111111111111', true);
select set_config('request.jwt.claim.admin', 'true', true);

-- INSERT records a minimal allow-list, actor and direction.
insert into public.affiliate_commissions(
  id, direction_id, status, amount, currency, expected_payout_at, notes
) values (
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
  'pending', 125.50, 'USD', '2026-12-20T00:00:00Z', 'must not be audited'
);

do $$
declare v_row public.audit_log%rowtype;
begin
  select * into v_row from public.audit_log
  where entity_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  if not found then raise exception 'FAIL: commission INSERT was not audited'; end if;
  if v_row.action <> 'created' then raise exception 'FAIL: incorrect commission INSERT action'; end if;
  if v_row.actor_id <> '11111111-1111-4111-8111-111111111111' then raise exception 'FAIL: authenticated actor was not captured'; end if;
  if v_row.direction_id <> 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb' then raise exception 'FAIL: direction was not captured'; end if;
  if v_row.metadata #>> '{changed_fields,notes,after}' is not null then raise exception 'FAIL: free-form notes leaked into audit metadata'; end if;
  if v_row.metadata #>> '{changed_fields,amount,after}' <> '125.50' then raise exception 'FAIL: commission amount was not captured'; end if;
end $$;

-- No-op update must not create another audit row.
update public.affiliate_commissions set amount=125.50
where id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
do $$
begin
  if (select count(*) from public.audit_log where entity_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') <> 1 then
    raise exception 'FAIL: no-op commission UPDATE was audited';
  end if;
end $$;

-- Status and financial-field updates are captured as a delta.
update public.affiliate_commissions
set status='approved', amount=130.00, notes='private note changed'
where id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
do $$
declare v_row public.audit_log%rowtype;
begin
  select * into v_row from public.audit_log
  where entity_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' and action='status_changed';
  if not found then raise exception 'FAIL: commission status UPDATE was not audited'; end if;
  if v_row.metadata #>> '{changed_fields,status,before}' <> 'pending' then raise exception 'FAIL: old status missing'; end if;
  if v_row.metadata #>> '{changed_fields,status,after}' <> 'approved' then raise exception 'FAIL: new status missing'; end if;
  if v_row.metadata #>> '{changed_fields,amount,after}' <> '130.00' then raise exception 'FAIL: new amount missing'; end if;
  if v_row.metadata #> '{changed_fields,notes}' is not null then raise exception 'FAIL: notes entered audit metadata'; end if;
end $$;

-- Trigger-generated audit rows roll back with the source transaction.
do $$
begin
  begin
    insert into public.affiliate_commissions(id, status, amount, currency)
    values ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'pending', 1, 'USD');
    raise exception 'test rollback';
  exception when raise_exception then
    if sqlerrm <> 'test rollback' then raise; end if;
  end;
  if exists (select 1 from public.audit_log where entity_id='cccccccc-cccc-4ccc-8ccc-cccccccccccc') then
    raise exception 'FAIL: rolled-back source transaction left an audit row';
  end if;
end $$;

delete from public.affiliate_commissions
where id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
do $$
begin
  if not exists (
    select 1 from public.audit_log
    where entity_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' and action='deleted'
  ) then raise exception 'FAIL: commission DELETE was not audited'; end if;
end $$;

-- Payout lifecycle uses the same trigger contract.
insert into public.affiliate_payouts(
  id, direction_id, status, amount, currency, requested_at, payment_method_details
) values (
  'dddddddd-dddd-4ddd-8ddd-dddddddddddd',
  'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
  'pending', 90, 'USD', now(), 'must never be audited'
);
update public.affiliate_payouts set status='processing'
where id='dddddddd-dddd-4ddd-8ddd-dddddddddddd';
do $$
declare v_row public.audit_log%rowtype;
begin
  select * into v_row from public.audit_log
  where entity_id='dddddddd-dddd-4ddd-8ddd-dddddddddddd' and action='status_changed';
  if not found then raise exception 'FAIL: payout status UPDATE was not audited'; end if;
  if v_row.metadata #> '{changed_fields,payment_method_details}' is not null then
    raise exception 'FAIL: payment method details leaked into audit metadata';
  end if;
end $$;
delete from public.affiliate_payouts where id='dddddddd-dddd-4ddd-8ddd-dddddddddddd';

-- Browser roles cannot read or directly mutate audit rows; admin visibility remains.
select set_config('request.jwt.claim.admin', 'false', true);
do $audit_access$
declare
  v_affected_rows integer;
begin
  if (select count(*) from public.audit_log) <> 0 then
    raise exception 'FAIL: ordinary authenticated user read admin-only audit rows';
  end if;
  begin
    insert into public.audit_log(entity_table, action)
    values ('forged', 'forged');
    raise exception 'FAIL: authenticated user directly inserted audit row';
  exception when insufficient_privilege then null;
  end;

  update public.audit_log set action='tampered';
  get diagnostics v_affected_rows = row_count;
  if v_affected_rows <> 0 then
    raise exception 'FAIL: authenticated user directly updated audit rows';
  end if;

  delete from public.audit_log;
  get diagnostics v_affected_rows = row_count;
  if v_affected_rows <> 0 then
    raise exception 'FAIL: authenticated user directly deleted audit rows';
  end if;
end $audit_access$;

select set_config('request.jwt.claim.admin', 'true', true);
do $$
begin
  if (select count(*) from public.audit_log) < 5 then
    raise exception 'FAIL: admin cannot read finance audit rows';
  end if;
end $$;
reset role;

rollback;
