-- Isolated PostgreSQL 17 contract for Admitad cursor, issue ledger and batch RPC.
\set ON_ERROR_STOP on
begin;
create role anon nologin nobypassrls;
create role authenticated nologin nobypassrls;
create role service_role nologin bypassrls;
create schema private;
create table private.affiliate_provider_ingress_allowlist(
 provider_id text primary key,enabled boolean not null default false
);
insert into private.affiliate_provider_ingress_allowlist values('admitad',false);

create function private.ingest_affiliate_conversion_v2(
 p_provider_id text,p_provider_event_id text,p_payload_sha256 bytea,p_click_ref text,
 p_external_conversion_id text,p_conversion_type text,p_conversion_status text,
 p_amount numeric,p_currency text,p_commission_amount numeric,p_commission_currency text,
 p_occurred_at timestamptz
) returns table(outcome text,conversion_id uuid)
language plpgsql security definer set search_path=pg_catalog,private
as $fake_ingest$
begin
 if not exists(select 1 from private.affiliate_provider_ingress_allowlist where provider_id=p_provider_id and enabled) then
  raise exception 'affiliate_postback_provider_disabled';
 end if;
 if p_external_conversion_id='bad' then raise exception 'synthetic_invalid_event'; end if;
 if p_external_conversion_id='transient' then raise exception using errcode='40001',message='synthetic_transient_failure'; end if;
 return query select case when p_provider_event_id like 'dup-%' then 'duplicate' else 'accepted' end,
  'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'::uuid;
end;
$fake_ingest$;
revoke all on function private.ingest_affiliate_conversion_v2(text,text,bytea,text,text,text,text,numeric,text,numeric,text,timestamptz)
 from public,anon,authenticated,service_role;

\ir ../docs/sql/ADMITAD-PUBLISHER-SYNC-STATE-DRAFT.sql

do $default_gate$
begin
 if (select enabled from private.affiliate_provider_ingress_allowlist where provider_id='admitad') is distinct from false then
  raise exception 'FAIL: provider must default to disabled';
 end if;
end;
$default_gate$;

-- Enable only inside the isolated fixture to exercise the RPC boundary.
update private.affiliate_provider_ingress_allowlist set enabled=true where provider_id='admitad';
set role service_role;

do $cursor$
declare v timestamptz; s record;
begin
 select * into s from public.get_affiliate_provider_sync_state('admitad');
 if s.cursor_at is not null then raise exception 'FAIL: initial cursor must be null'; end if;
 v:=public.commit_affiliate_provider_sync_state('admitad',now()-interval '1 hour');
 perform public.commit_affiliate_provider_sync_state('admitad',now()-interval '2 hours');
 select * into s from public.get_affiliate_provider_sync_state('admitad');
 if s.cursor_at<>v then raise exception 'FAIL: cursor moved backwards'; end if;
 perform public.record_affiliate_provider_sync_failure('admitad','api_rate_limited');
 select * into s from public.get_affiliate_provider_sync_state('admitad');
 if s.cursor_at<>v or s.last_error_code<>'api_rate_limited' then
  raise exception 'FAIL: failure recording changed cursor or lost code';
 end if;
end;
$cursor$;

do $batch$
declare v_count integer; v_rejected integer; v_accepted integer; v_error text;
begin
 select count(*),count(*) filter(where outcome='rejected'),count(*) filter(where outcome='accepted'),max(error_code) filter(where outcome='rejected')
 into v_count,v_rejected,v_accepted,v_error
 from public.ingest_affiliate_conversion_batch_v2(jsonb_build_array(
  jsonb_build_object(
   'provider_id','admitad','provider_event_id','admitad-1-a1b2c3d4',
   'payload_sha256',repeat('11',32),'click_ref','550e8400-e29b-41d4-a716-446655440000',
   'external_conversion_id','101','conversion_type','sale','conversion_status','pending',
   'amount',100,'currency','RUB','commission_amount',7.5,'commission_currency','RUB',
   'occurred_at','2026-12-08T10:00:00Z'
  ),
  jsonb_build_object(
   'provider_id','admitad','provider_event_id','dup-2-a1b2c3d4',
   'payload_sha256',repeat('22',32),'click_ref','550e8400-e29b-41d4-a716-446655440000',
   'external_conversion_id','102','conversion_type','lead','conversion_status','pending',
   'amount',null,'currency','RUB','commission_amount',null,'commission_currency',null,
   'occurred_at','2026-12-08T10:00:00Z'
  ),
  jsonb_build_object(
   'provider_id','admitad','provider_event_id','admitad-3-a1b2c3d4',
   'payload_sha256',repeat('33',32),'click_ref','550e8400-e29b-41d4-a716-446655440000',
   'external_conversion_id','bad','conversion_type','sale','conversion_status','pending',
   'amount',100,'currency','RUB','commission_amount',7.5,'commission_currency','RUB',
   'occurred_at','2026-12-08T10:00:00Z'
  )
 ));
 if v_count<>3 or v_rejected<>1 or v_accepted<>1 or v_error<>'synthetic_invalid_event' then
  raise exception 'FAIL: batch outcomes mismatch (count %, rejected %, accepted %)',v_count,v_rejected,v_accepted;
 end if;
end;
$batch$;

do $transient$
begin
 begin
  perform * from public.ingest_affiliate_conversion_batch_v2(jsonb_build_array(
   jsonb_build_object(
    'provider_id','admitad','provider_event_id','admitad-transient',
    'payload_sha256',repeat('44',32),'click_ref','550e8400-e29b-41d4-a716-446655440000',
    'external_conversion_id','transient','conversion_type','sale','conversion_status','pending',
    'amount',100,'currency','RUB','commission_amount',7.5,'commission_currency','RUB',
    'occurred_at','2026-12-08T10:00:00Z'
   )
  ));
  raise exception 'FAIL: transient error was swallowed';
 exception when sqlstate '40001' then null;
 end;
end;
$transient$;

select public.record_affiliate_provider_sync_issue(
 'admitad','admitad-101-a1b2c3d4','101','missing_click_ref',decode(repeat('55',32),'hex')
);
select public.record_affiliate_provider_sync_issue(
 'admitad','admitad-101-a1b2c3d4','101','missing_click_ref',decode(repeat('55',32),'hex')
);
select public.record_affiliate_provider_sync_issues_batch(jsonb_build_array(
 jsonb_build_object(
  'provider_id','admitad','provider_event_id','admitad-102-a1b2c3d4',
  'external_conversion_id','102','reason_code','unknown_provider_status',
  'payload_sha256',repeat('66',32)
 )
));
do $issues$
declare v record;
begin
 select * into v from public.list_affiliate_provider_sync_issues(10) where provider_event_id='admitad-101-a1b2c3d4';
 if not found then
  raise exception 'FAIL: issue ledger read mismatch';
 end if;
 if (select count(*) from public.list_affiliate_provider_sync_issues(10))<>2 then
  raise exception 'FAIL: batch issue ledger count mismatch';
 end if;
end;
$issues$;

reset role;
do $privileges$
begin
 if has_function_privilege('anon','public.get_affiliate_provider_sync_state(text)','EXECUTE')
 or has_function_privilege('authenticated','public.commit_affiliate_provider_sync_state(text,timestamp with time zone)','EXECUTE')
 or has_function_privilege('anon','public.ingest_affiliate_conversion_batch_v2(jsonb)','EXECUTE') then
  raise exception 'FAIL: browser role can call provider sync RPCs';
 end if;
 if not has_function_privilege('service_role','public.ingest_affiliate_conversion_batch_v2(jsonb)','EXECUTE')
 or has_function_privilege('service_role','private.ingest_affiliate_conversion_v2(text,text,bytea,text,text,text,text,numeric,text,numeric,text,timestamp with time zone)','EXECUTE') then
  raise exception 'FAIL: service role privilege boundary invalid';
 end if;
 if has_table_privilege('service_role','private.affiliate_provider_sync_state','SELECT')
 or has_table_privilege('service_role','private.affiliate_provider_sync_issues','SELECT') then
  raise exception 'FAIL: service role has direct sync-state table access';
 end if;
end;
$privileges$;
rollback;
