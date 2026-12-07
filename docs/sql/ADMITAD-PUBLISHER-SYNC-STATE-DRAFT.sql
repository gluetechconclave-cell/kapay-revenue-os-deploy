-- KAPAY Revenue OS — Admitad polling cursor, issue ledger and batch RPC.
-- REVIEW DRAFT ONLY. Depends on AFFILIATE-ENROLLMENT-POSTBACK-ATOMIC-DRAFT.sql.
-- No Production DDL/DML or provider activation is performed.

do $preflight$
begin
  if to_regclass('private.affiliate_provider_ingress_allowlist') is null
     or to_regprocedure('private.ingest_affiliate_conversion_v2(text,text,bytea,text,text,text,text,numeric,text,numeric,text,timestamp with time zone)') is null then
    raise exception 'admitad_sync_requires_atomic_enrollment_rpc';
  end if;
  if not exists(select 1 from private.affiliate_provider_ingress_allowlist where provider_id='admitad') then
    raise exception 'admitad_provider_allowlist_entry_missing';
  end if;
end
$preflight$;

create table if not exists private.affiliate_provider_sync_state (
  provider_id text primary key references private.affiliate_provider_ingress_allowlist(provider_id) on delete restrict,
  cursor_at timestamptz,
  last_success_at timestamptz,
  last_error_code text check (last_error_code is null or last_error_code ~ '^[a-z0-9_]{1,80}$'),
  updated_at timestamptz not null default now()
);
insert into private.affiliate_provider_sync_state(provider_id)
values ('admitad') on conflict(provider_id) do nothing;

create table if not exists private.affiliate_provider_sync_issues (
  provider_id text not null references private.affiliate_provider_ingress_allowlist(provider_id) on delete restrict,
  provider_event_id text not null check (provider_event_id ~ '^[A-Za-z0-9_-]{1,180}$'),
  external_conversion_id text check (external_conversion_id is null or external_conversion_id ~ '^[A-Za-z0-9_-]{1,180}$'),
  reason_code text not null check (reason_code ~ '^[a-z0-9_]{1,64}$'),
  payload_sha256 bytea not null check (octet_length(payload_sha256)=32),
  first_seen_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  resolved_at timestamptz,
  primary key(provider_id,provider_event_id)
);

alter table private.affiliate_provider_sync_state enable row level security;
alter table private.affiliate_provider_sync_state force row level security;
alter table private.affiliate_provider_sync_issues enable row level security;
alter table private.affiliate_provider_sync_issues force row level security;
revoke all on table private.affiliate_provider_sync_state,private.affiliate_provider_sync_issues
  from public,anon,authenticated,service_role;

create or replace function public.get_affiliate_provider_sync_state(p_provider_id text)
returns table(cursor_at timestamptz,last_success_at timestamptz,last_error_code text)
language sql security definer set search_path=pg_catalog,private
as $get_state$
  select s.cursor_at,s.last_success_at,s.last_error_code
  from private.affiliate_provider_sync_state s
  where s.provider_id=p_provider_id;
$get_state$;
alter function public.get_affiliate_provider_sync_state(text) owner to postgres;
revoke all on function public.get_affiliate_provider_sync_state(text) from public,anon,authenticated;
grant execute on function public.get_affiliate_provider_sync_state(text) to service_role;

create or replace function public.commit_affiliate_provider_sync_state(
  p_provider_id text,p_cursor_at timestamptz
)
returns timestamptz
language plpgsql security definer set search_path=pg_catalog,private
as $commit_state$
declare v_cursor timestamptz;
begin
  if p_provider_id<>'admitad' or p_cursor_at is null or p_cursor_at>now()+interval '2 minutes' then
    raise exception 'admitad_sync_cursor_invalid';
  end if;
  insert into private.affiliate_provider_sync_state as current_state(provider_id,cursor_at,last_success_at,last_error_code,updated_at)
  values(p_provider_id,p_cursor_at,now(),null,now())
  on conflict(provider_id) do update set
    cursor_at=greatest(coalesce(current_state.cursor_at,excluded.cursor_at),excluded.cursor_at),
    last_success_at=now(),last_error_code=null,updated_at=now()
  returning cursor_at into v_cursor;
  return v_cursor;
end;
$commit_state$;
alter function public.commit_affiliate_provider_sync_state(text,timestamptz) owner to postgres;
revoke all on function public.commit_affiliate_provider_sync_state(text,timestamptz) from public,anon,authenticated;
grant execute on function public.commit_affiliate_provider_sync_state(text,timestamptz) to service_role;

create or replace function public.record_affiliate_provider_sync_failure(
  p_provider_id text,p_error_code text
)
returns void
language plpgsql security definer set search_path=pg_catalog,private
as $record_failure$
begin
  if p_provider_id<>'admitad' or p_error_code is null or p_error_code !~ '^[a-z0-9_]{1,80}$' then
    raise exception 'admitad_sync_failure_code_invalid';
  end if;
  insert into private.affiliate_provider_sync_state(provider_id,last_error_code,updated_at)
  values(p_provider_id,p_error_code,now())
  on conflict(provider_id) do update set last_error_code=excluded.last_error_code,updated_at=now();
end;
$record_failure$;
alter function public.record_affiliate_provider_sync_failure(text,text) owner to postgres;
revoke all on function public.record_affiliate_provider_sync_failure(text,text) from public,anon,authenticated;
grant execute on function public.record_affiliate_provider_sync_failure(text,text) to service_role;

create or replace function public.record_affiliate_provider_sync_issue(
  p_provider_id text,p_provider_event_id text,p_external_conversion_id text,
  p_reason_code text,p_payload_sha256 bytea
)
returns void
language plpgsql security definer set search_path=pg_catalog,private
as $record_issue$
begin
  if p_provider_id<>'admitad'
     or p_provider_event_id is null or p_provider_event_id !~ '^[A-Za-z0-9_-]{1,180}$'
     or (p_external_conversion_id is not null and p_external_conversion_id !~ '^[A-Za-z0-9_-]{1,180}$')
     or p_reason_code is null or p_reason_code !~ '^[a-z0-9_]{1,64}$'
     or p_payload_sha256 is null or octet_length(p_payload_sha256)<>32 then
    raise exception 'admitad_sync_issue_invalid';
  end if;
  insert into private.affiliate_provider_sync_issues(
    provider_id,provider_event_id,external_conversion_id,reason_code,payload_sha256
  ) values (
    p_provider_id,p_provider_event_id,p_external_conversion_id,p_reason_code,p_payload_sha256
  )
  on conflict(provider_id,provider_event_id) do update set
    external_conversion_id=excluded.external_conversion_id,
    reason_code=excluded.reason_code,
    payload_sha256=excluded.payload_sha256,
    last_seen_at=now(),resolved_at=null;
end;
$record_issue$;
alter function public.record_affiliate_provider_sync_issue(text,text,text,text,bytea) owner to postgres;
revoke all on function public.record_affiliate_provider_sync_issue(text,text,text,text,bytea) from public,anon,authenticated;
grant execute on function public.record_affiliate_provider_sync_issue(text,text,text,text,bytea) to service_role;

create or replace function public.record_affiliate_provider_sync_issues_batch(p_issues jsonb)
returns integer
language plpgsql security definer set search_path=pg_catalog,private
as $record_issues_batch$
declare v_item jsonb; v_count integer:=0;
begin
  if p_issues is null or jsonb_typeof(p_issues)<>'array' or jsonb_array_length(p_issues)>100 then
    raise exception 'admitad_sync_issue_batch_invalid';
  end if;
  for v_item in select value from jsonb_array_elements(p_issues)
  loop
    if coalesce(v_item->>'provider_id','')<>'admitad'
       or coalesce(v_item->>'provider_event_id','') !~ '^[A-Za-z0-9_-]{1,180}(p_limit integer default 50)
returns table(provider_event_id text,external_conversion_id text,reason_code text,
  first_seen_at timestamptz,last_seen_at timestamptz,resolved_at timestamptz)
language sql security definer set search_path=pg_catalog,private
as $list_issues$
  select i.provider_event_id,i.external_conversion_id,i.reason_code,
    i.first_seen_at,i.last_seen_at,i.resolved_at
  from private.affiliate_provider_sync_issues i
  where i.provider_id='admitad'
  order by i.last_seen_at desc
  limit greatest(1,least(coalesce(p_limit,50),100));
$list_issues$;
alter function public.list_affiliate_provider_sync_issues(integer) owner to postgres;
revoke all on function public.list_affiliate_provider_sync_issues(integer) from public,anon,authenticated;
grant execute on function public.list_affiliate_provider_sync_issues(integer) to service_role;

-- Batch wrapper avoids one HTTP/RPC request per action. Each item is isolated
-- by a PL/pgSQL subtransaction; permanent bad records are returned as rejected,
-- while transient DB failures abort the whole batch so the sync cursor is not
-- advanced and the poller safely retries the overlapping window.
create or replace function public.ingest_affiliate_conversion_batch_v2(p_events jsonb)
returns table(event_index integer,outcome text,conversion_id uuid,error_code text)
language plpgsql security definer set search_path=pg_catalog,private,public
as $batch$
declare
  v_item jsonb; v_index bigint; v_outcome text; v_conversion_id uuid; v_sqlstate text;
begin
  if p_events is null or jsonb_typeof(p_events)<>'array' or jsonb_array_length(p_events)>100 then
    raise exception 'admitad_sync_batch_size_invalid';
  end if;
  for v_item,v_index in
    select e.value,e.ordinality from jsonb_array_elements(p_events) with ordinality as e(value,ordinality)
  loop
    begin
      select r.outcome,r.conversion_id into v_outcome,v_conversion_id
      from private.ingest_affiliate_conversion_v2(
        v_item->>'provider_id',
        v_item->>'provider_event_id',
        decode(v_item->>'payload_sha256','hex'),
        v_item->>'click_ref',
        v_item->>'external_conversion_id',
        v_item->>'conversion_type',
        v_item->>'conversion_status',
        nullif(v_item->>'amount','')::numeric,
        v_item->>'currency',
        nullif(v_item->>'commission_amount','')::numeric,
        v_item->>'commission_currency',
        (v_item->>'occurred_at')::timestamptz
      ) r;
      event_index:=v_index::integer; outcome:=v_outcome; conversion_id:=v_conversion_id; error_code:=null;
      return next;
    exception when others then
      get stacked diagnostics v_sqlstate=returned_sqlstate;
      if v_sqlstate in ('40001','40P01','55P03','57014','57P01','08000','08003','08006') then
        raise;
      end if;
      event_index:=v_index::integer; outcome:='rejected'; conversion_id:=null;
      error_code:='provider_event_rejected';
      return next;
    end;
  end loop;
end;
$batch$;
alter function public.ingest_affiliate_conversion_batch_v2(jsonb) owner to postgres;
revoke all on function public.ingest_affiliate_conversion_batch_v2(jsonb) from public,anon,authenticated;
grant execute on function public.ingest_affiliate_conversion_batch_v2(jsonb) to service_role;

       or (v_item->>'external_conversion_id' is not null and v_item->>'external_conversion_id' !~ '^[A-Za-z0-9_-]{1,180}(p_limit integer default 50)
returns table(provider_event_id text,external_conversion_id text,reason_code text,
  first_seen_at timestamptz,last_seen_at timestamptz,resolved_at timestamptz)
language sql security definer set search_path=pg_catalog,private
as $list_issues$
  select i.provider_event_id,i.external_conversion_id,i.reason_code,
    i.first_seen_at,i.last_seen_at,i.resolved_at
  from private.affiliate_provider_sync_issues i
  where i.provider_id='admitad'
  order by i.last_seen_at desc
  limit greatest(1,least(coalesce(p_limit,50),100));
$list_issues$;
alter function public.list_affiliate_provider_sync_issues(integer) owner to postgres;
revoke all on function public.list_affiliate_provider_sync_issues(integer) from public,anon,authenticated;
grant execute on function public.list_affiliate_provider_sync_issues(integer) to service_role;

-- Batch wrapper avoids one HTTP/RPC request per action. Each item is isolated
-- by a PL/pgSQL subtransaction; permanent bad records are returned as rejected,
-- while transient DB failures abort the whole batch so the sync cursor is not
-- advanced and the poller safely retries the overlapping window.
create or replace function public.ingest_affiliate_conversion_batch_v2(p_events jsonb)
returns table(event_index integer,outcome text,conversion_id uuid,error_code text)
language plpgsql security definer set search_path=pg_catalog,private,public
as $batch$
declare
  v_item jsonb; v_index bigint; v_outcome text; v_conversion_id uuid; v_sqlstate text;
begin
  if p_events is null or jsonb_typeof(p_events)<>'array' or jsonb_array_length(p_events)>100 then
    raise exception 'admitad_sync_batch_size_invalid';
  end if;
  for v_item,v_index in
    select e.value,e.ordinality from jsonb_array_elements(p_events) with ordinality as e(value,ordinality)
  loop
    begin
      select r.outcome,r.conversion_id into v_outcome,v_conversion_id
      from private.ingest_affiliate_conversion_v2(
        v_item->>'provider_id',
        v_item->>'provider_event_id',
        decode(v_item->>'payload_sha256','hex'),
        v_item->>'click_ref',
        v_item->>'external_conversion_id',
        v_item->>'conversion_type',
        v_item->>'conversion_status',
        nullif(v_item->>'amount','')::numeric,
        v_item->>'currency',
        nullif(v_item->>'commission_amount','')::numeric,
        v_item->>'commission_currency',
        (v_item->>'occurred_at')::timestamptz
      ) r;
      event_index:=v_index::integer; outcome:=v_outcome; conversion_id:=v_conversion_id; error_code:=null;
      return next;
    exception when others then
      get stacked diagnostics v_sqlstate=returned_sqlstate;
      if v_sqlstate in ('40001','40P01','55P03','57014','57P01','08000','08003','08006') then
        raise;
      end if;
      event_index:=v_index::integer; outcome:='rejected'; conversion_id:=null;
      error_code:='provider_event_rejected';
      return next;
    end;
  end loop;
end;
$batch$;
alter function public.ingest_affiliate_conversion_batch_v2(jsonb) owner to postgres;
revoke all on function public.ingest_affiliate_conversion_batch_v2(jsonb) from public,anon,authenticated;
grant execute on function public.ingest_affiliate_conversion_batch_v2(jsonb) to service_role;
)
       or coalesce(v_item->>'reason_code','') !~ '^[a-z0-9_]{1,64}(p_limit integer default 50)
returns table(provider_event_id text,external_conversion_id text,reason_code text,
  first_seen_at timestamptz,last_seen_at timestamptz,resolved_at timestamptz)
language sql security definer set search_path=pg_catalog,private
as $list_issues$
  select i.provider_event_id,i.external_conversion_id,i.reason_code,
    i.first_seen_at,i.last_seen_at,i.resolved_at
  from private.affiliate_provider_sync_issues i
  where i.provider_id='admitad'
  order by i.last_seen_at desc
  limit greatest(1,least(coalesce(p_limit,50),100));
$list_issues$;
alter function public.list_affiliate_provider_sync_issues(integer) owner to postgres;
revoke all on function public.list_affiliate_provider_sync_issues(integer) from public,anon,authenticated;
grant execute on function public.list_affiliate_provider_sync_issues(integer) to service_role;

-- Batch wrapper avoids one HTTP/RPC request per action. Each item is isolated
-- by a PL/pgSQL subtransaction; permanent bad records are returned as rejected,
-- while transient DB failures abort the whole batch so the sync cursor is not
-- advanced and the poller safely retries the overlapping window.
create or replace function public.ingest_affiliate_conversion_batch_v2(p_events jsonb)
returns table(event_index integer,outcome text,conversion_id uuid,error_code text)
language plpgsql security definer set search_path=pg_catalog,private,public
as $batch$
declare
  v_item jsonb; v_index bigint; v_outcome text; v_conversion_id uuid; v_sqlstate text;
begin
  if p_events is null or jsonb_typeof(p_events)<>'array' or jsonb_array_length(p_events)>100 then
    raise exception 'admitad_sync_batch_size_invalid';
  end if;
  for v_item,v_index in
    select e.value,e.ordinality from jsonb_array_elements(p_events) with ordinality as e(value,ordinality)
  loop
    begin
      select r.outcome,r.conversion_id into v_outcome,v_conversion_id
      from private.ingest_affiliate_conversion_v2(
        v_item->>'provider_id',
        v_item->>'provider_event_id',
        decode(v_item->>'payload_sha256','hex'),
        v_item->>'click_ref',
        v_item->>'external_conversion_id',
        v_item->>'conversion_type',
        v_item->>'conversion_status',
        nullif(v_item->>'amount','')::numeric,
        v_item->>'currency',
        nullif(v_item->>'commission_amount','')::numeric,
        v_item->>'commission_currency',
        (v_item->>'occurred_at')::timestamptz
      ) r;
      event_index:=v_index::integer; outcome:=v_outcome; conversion_id:=v_conversion_id; error_code:=null;
      return next;
    exception when others then
      get stacked diagnostics v_sqlstate=returned_sqlstate;
      if v_sqlstate in ('40001','40P01','55P03','57014','57P01','08000','08003','08006') then
        raise;
      end if;
      event_index:=v_index::integer; outcome:='rejected'; conversion_id:=null;
      error_code:='provider_event_rejected';
      return next;
    end;
  end loop;
end;
$batch$;
alter function public.ingest_affiliate_conversion_batch_v2(jsonb) owner to postgres;
revoke all on function public.ingest_affiliate_conversion_batch_v2(jsonb) from public,anon,authenticated;
grant execute on function public.ingest_affiliate_conversion_batch_v2(jsonb) to service_role;

       or coalesce(v_item->>'payload_sha256','') !~ '^[a-fA-F0-9]{64}(p_limit integer default 50)
returns table(provider_event_id text,external_conversion_id text,reason_code text,
  first_seen_at timestamptz,last_seen_at timestamptz,resolved_at timestamptz)
language sql security definer set search_path=pg_catalog,private
as $list_issues$
  select i.provider_event_id,i.external_conversion_id,i.reason_code,
    i.first_seen_at,i.last_seen_at,i.resolved_at
  from private.affiliate_provider_sync_issues i
  where i.provider_id='admitad'
  order by i.last_seen_at desc
  limit greatest(1,least(coalesce(p_limit,50),100));
$list_issues$;
alter function public.list_affiliate_provider_sync_issues(integer) owner to postgres;
revoke all on function public.list_affiliate_provider_sync_issues(integer) from public,anon,authenticated;
grant execute on function public.list_affiliate_provider_sync_issues(integer) to service_role;

-- Batch wrapper avoids one HTTP/RPC request per action. Each item is isolated
-- by a PL/pgSQL subtransaction; permanent bad records are returned as rejected,
-- while transient DB failures abort the whole batch so the sync cursor is not
-- advanced and the poller safely retries the overlapping window.
create or replace function public.ingest_affiliate_conversion_batch_v2(p_events jsonb)
returns table(event_index integer,outcome text,conversion_id uuid,error_code text)
language plpgsql security definer set search_path=pg_catalog,private,public
as $batch$
declare
  v_item jsonb; v_index bigint; v_outcome text; v_conversion_id uuid; v_sqlstate text;
begin
  if p_events is null or jsonb_typeof(p_events)<>'array' or jsonb_array_length(p_events)>100 then
    raise exception 'admitad_sync_batch_size_invalid';
  end if;
  for v_item,v_index in
    select e.value,e.ordinality from jsonb_array_elements(p_events) with ordinality as e(value,ordinality)
  loop
    begin
      select r.outcome,r.conversion_id into v_outcome,v_conversion_id
      from private.ingest_affiliate_conversion_v2(
        v_item->>'provider_id',
        v_item->>'provider_event_id',
        decode(v_item->>'payload_sha256','hex'),
        v_item->>'click_ref',
        v_item->>'external_conversion_id',
        v_item->>'conversion_type',
        v_item->>'conversion_status',
        nullif(v_item->>'amount','')::numeric,
        v_item->>'currency',
        nullif(v_item->>'commission_amount','')::numeric,
        v_item->>'commission_currency',
        (v_item->>'occurred_at')::timestamptz
      ) r;
      event_index:=v_index::integer; outcome:=v_outcome; conversion_id:=v_conversion_id; error_code:=null;
      return next;
    exception when others then
      get stacked diagnostics v_sqlstate=returned_sqlstate;
      if v_sqlstate in ('40001','40P01','55P03','57014','57P01','08000','08003','08006') then
        raise;
      end if;
      event_index:=v_index::integer; outcome:='rejected'; conversion_id:=null;
      error_code:='provider_event_rejected';
      return next;
    end;
  end loop;
end;
$batch$;
alter function public.ingest_affiliate_conversion_batch_v2(jsonb) owner to postgres;
revoke all on function public.ingest_affiliate_conversion_batch_v2(jsonb) from public,anon,authenticated;
grant execute on function public.ingest_affiliate_conversion_batch_v2(jsonb) to service_role;
 then
      raise exception 'admitad_sync_issue_batch_item_invalid';
    end if;
    insert into private.affiliate_provider_sync_issues(
      provider_id,provider_event_id,external_conversion_id,reason_code,payload_sha256
    ) values (
      'admitad',v_item->>'provider_event_id',v_item->>'external_conversion_id',
      v_item->>'reason_code',decode(v_item->>'payload_sha256','hex')
    )
    on conflict(provider_id,provider_event_id) do update set
      external_conversion_id=excluded.external_conversion_id,
      reason_code=excluded.reason_code,
      payload_sha256=excluded.payload_sha256,
      last_seen_at=now(),resolved_at=null;
    v_count:=v_count+1;
  end loop;
  return v_count;
end;
$record_issues_batch$;
alter function public.record_affiliate_provider_sync_issues_batch(jsonb) owner to postgres;
revoke all on function public.record_affiliate_provider_sync_issues_batch(jsonb) from public,anon,authenticated;
grant execute on function public.record_affiliate_provider_sync_issues_batch(jsonb) to service_role;

create or replace function public.list_affiliate_provider_sync_issues(p_limit integer default 50)
returns table(provider_event_id text,external_conversion_id text,reason_code text,
  first_seen_at timestamptz,last_seen_at timestamptz,resolved_at timestamptz)
language sql security definer set search_path=pg_catalog,private
as $list_issues$
  select i.provider_event_id,i.external_conversion_id,i.reason_code,
    i.first_seen_at,i.last_seen_at,i.resolved_at
  from private.affiliate_provider_sync_issues i
  where i.provider_id='admitad'
  order by i.last_seen_at desc
  limit greatest(1,least(coalesce(p_limit,50),100));
$list_issues$;
alter function public.list_affiliate_provider_sync_issues(integer) owner to postgres;
revoke all on function public.list_affiliate_provider_sync_issues(integer) from public,anon,authenticated;
grant execute on function public.list_affiliate_provider_sync_issues(integer) to service_role;

-- Batch wrapper avoids one HTTP/RPC request per action. Each item is isolated
-- by a PL/pgSQL subtransaction; permanent bad records are returned as rejected,
-- while transient DB failures abort the whole batch so the sync cursor is not
-- advanced and the poller safely retries the overlapping window.
create or replace function public.ingest_affiliate_conversion_batch_v2(p_events jsonb)
returns table(event_index integer,outcome text,conversion_id uuid,error_code text)
language plpgsql security definer set search_path=pg_catalog,private,public
as $batch$
declare
  v_item jsonb; v_index bigint; v_outcome text; v_conversion_id uuid; v_sqlstate text;
begin
  if p_events is null or jsonb_typeof(p_events)<>'array' or jsonb_array_length(p_events)>100 then
    raise exception 'admitad_sync_batch_size_invalid';
  end if;
  for v_item,v_index in
    select e.value,e.ordinality from jsonb_array_elements(p_events) with ordinality as e(value,ordinality)
  loop
    begin
      select r.outcome,r.conversion_id into v_outcome,v_conversion_id
      from private.ingest_affiliate_conversion_v2(
        v_item->>'provider_id',
        v_item->>'provider_event_id',
        decode(v_item->>'payload_sha256','hex'),
        v_item->>'click_ref',
        v_item->>'external_conversion_id',
        v_item->>'conversion_type',
        v_item->>'conversion_status',
        nullif(v_item->>'amount','')::numeric,
        v_item->>'currency',
        nullif(v_item->>'commission_amount','')::numeric,
        v_item->>'commission_currency',
        (v_item->>'occurred_at')::timestamptz
      ) r;
      event_index:=v_index::integer; outcome:=v_outcome; conversion_id:=v_conversion_id; error_code:=null;
      return next;
    exception when others then
      get stacked diagnostics v_sqlstate=returned_sqlstate;
      if v_sqlstate in ('40001','40P01','55P03','57014','57P01','08000','08003','08006') then
        raise;
      end if;
      event_index:=v_index::integer; outcome:='rejected'; conversion_id:=null;
      error_code:='provider_event_rejected';
      return next;
    end;
  end loop;
end;
$batch$;
alter function public.ingest_affiliate_conversion_batch_v2(jsonb) owner to postgres;
revoke all on function public.ingest_affiliate_conversion_batch_v2(jsonb) from public,anon,authenticated;
grant execute on function public.ingest_affiliate_conversion_batch_v2(jsonb) to service_role;
