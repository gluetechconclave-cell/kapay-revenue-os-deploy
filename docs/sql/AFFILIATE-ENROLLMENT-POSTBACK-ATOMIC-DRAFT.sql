-- KAPAY Revenue OS — atomic affiliate postback ingestion v2 (workspace enrollment).
-- REVIEW DRAFT ONLY. Depends on the workspace-aware affiliate enrollment schema.
-- Do NOT apply to Production. This v2 draft resolves attribution through
-- approved workspace enrollment and never joins legacy affiliate_offers.
--
-- Security: SECURITY DEFINER owned by postgres; fixed search_path; service_role only; provider and
-- tenant context are server-derived. Receipt + conversion + commission commit
-- in one transaction. Only a SHA-256 digest is persisted, never raw payload.

do $preflight$
declare v_required record;
begin
  if to_regclass('public.workspaces') is null
     or to_regclass('public.affiliate_clicks') is null
     or to_regclass('public.affiliate_campaigns') is null
     or to_regclass('public.affiliate_workspace_offers') is null
     or to_regclass('public.affiliate_conversions') is null
     or to_regclass('public.affiliate_commissions') is null
     or to_regnamespace('private') is null then
    raise exception 'affiliate_postback_atomic_prerequisites_missing';
  end if;
  for v_required in
    select * from (values
      ('affiliate_clicks','workspace_id'),('affiliate_clicks','click_ref'),
      ('affiliate_clicks','direction_id'),('affiliate_clicks','campaign_id'),
      ('affiliate_clicks','offer_id'),('affiliate_clicks','workspace_offer_id'),('affiliate_clicks','is_test'),
      ('affiliate_campaigns','workspace_id'),('affiliate_campaigns','direction_id'),
      ('affiliate_campaigns','offer_id'),('affiliate_campaigns','workspace_offer_id'),
      ('affiliate_workspace_offers','workspace_id'),('affiliate_workspace_offers','direction_id'),
      ('affiliate_workspace_offers','enrollment_status'),('affiliate_conversions','workspace_id'),
      ('affiliate_conversions','workspace_offer_id'),
      ('affiliate_conversions','source'),('affiliate_conversions','external_conversion_id'),
      ('affiliate_conversions','click_id'),('affiliate_conversions','campaign_id'),
      ('affiliate_conversions','offer_id'),('affiliate_conversions','direction_id'),
      ('affiliate_commissions','workspace_id'),('affiliate_commissions','conversion_id')
    ) as required(table_name,column_name)
  loop
    if not exists (
      select 1 from information_schema.columns c
      where c.table_schema='public' and c.table_name=v_required.table_name
        and c.column_name=v_required.column_name
    ) then
      raise exception 'affiliate_postback_atomic_required_column_missing: %.%',
        v_required.table_name,v_required.column_name;
    end if;
  end loop;
  if not exists (
    select 1 from pg_constraint c
    where c.conrelid='public.affiliate_clicks'::regclass
      and c.contype='u' and pg_get_constraintdef(c.oid)='UNIQUE (click_ref)'
  ) and not exists (
    select 1 from pg_index i
    join pg_attribute a on a.attrelid=i.indrelid and a.attname='click_ref'
    where i.indrelid='public.affiliate_clicks'::regclass
      and i.indisunique and i.indpred is null and i.indnkeyatts=1
      and i.indkey[0]=a.attnum
  ) then
    raise exception 'affiliate_postback_click_ref_must_be_globally_unique';
  end if;
end
$preflight$;


-- Composite FKs enforce that conversion and commission preserve the enrollment
-- derived from the original click. Existing legacy offer_id is retained only as
-- a compatibility snapshot; it is not used to establish tenant ownership.
alter table public.affiliate_conversions add column if not exists workspace_offer_id uuid;
alter table public.affiliate_commissions add column if not exists workspace_offer_id uuid;
create unique index if not exists affiliate_conversions_workspace_binding_uidx
  on public.affiliate_conversions(workspace_id,id,direction_id,workspace_offer_id);
do $enrollment_constraints$
begin
  if not exists(select 1 from pg_constraint where conname='affiliate_conversions_workspace_enrollment_fk' and conrelid='public.affiliate_conversions'::regclass) then
    alter table public.affiliate_conversions add constraint affiliate_conversions_workspace_enrollment_fk
      foreign key(workspace_id,direction_id,workspace_offer_id)
      references public.affiliate_workspace_offers(workspace_id,direction_id,id) not valid;
  end if;
  if not exists(select 1 from pg_constraint where conname='affiliate_conversions_workspace_click_enrollment_fk' and conrelid='public.affiliate_conversions'::regclass) then
    alter table public.affiliate_conversions add constraint affiliate_conversions_workspace_click_enrollment_fk
      foreign key(workspace_id,click_id,direction_id,campaign_id,workspace_offer_id)
      references public.affiliate_clicks(workspace_id,id,direction_id,campaign_id,workspace_offer_id) not valid;
  end if;
  if not exists(select 1 from pg_constraint where conname='affiliate_commissions_workspace_conversion_enrollment_fk' and conrelid='public.affiliate_commissions'::regclass) then
    alter table public.affiliate_commissions add constraint affiliate_commissions_workspace_conversion_enrollment_fk
      foreign key(workspace_id,conversion_id,direction_id,workspace_offer_id)
      references public.affiliate_conversions(workspace_id,id,direction_id,workspace_offer_id) not valid;
  end if;
end
$enrollment_constraints$;

-- The SECURITY INVOKER RPC uses the server role; grant only the minimum
-- table privileges needed for tenant derivation and atomic financial writes.
create table if not exists private.affiliate_provider_ingress_allowlist (
  provider_id text primary key check (provider_id ~ '^[a-z][a-z0-9_]{1,63}$'),
  enabled boolean not null default false,
  updated_at timestamptz not null default now()
);

-- All providers start disabled; no network is activated by this draft.
insert into private.affiliate_provider_ingress_allowlist(provider_id,enabled)
values ('rewardful',false),('admitad',false),('awin',false),('cj_affiliate',false),
       ('firstpromoter',false),('impact',false),('partnerstack',false),
       ('rakuten_advertising',false)
on conflict (provider_id) do nothing;

create table if not exists private.affiliate_provider_event_receipts (
  id uuid primary key default gen_random_uuid(),
  provider_id text not null references private.affiliate_provider_ingress_allowlist(provider_id),
  provider_event_id text not null,
  payload_sha256 bytea not null check (octet_length(payload_sha256)=32),
  state text not null default 'received' check (state in ('received','processed')),
  conversion_id uuid references public.affiliate_conversions(id) on delete restrict,
  received_at timestamptz not null default now(),
  processed_at timestamptz,
  constraint affiliate_provider_event_receipts_provider_event_uidx unique(provider_id,provider_event_id),
  constraint affiliate_provider_event_receipts_state_consistency check (
    (state='received' and processed_at is null and conversion_id is null)
    or (state='processed' and processed_at is not null and conversion_id is not null)
  )
);

alter table private.affiliate_provider_ingress_allowlist enable row level security;
alter table private.affiliate_provider_ingress_allowlist force row level security;
alter table private.affiliate_provider_event_receipts enable row level security;
alter table private.affiliate_provider_event_receipts force row level security;

revoke all on table private.affiliate_provider_ingress_allowlist from public,anon,authenticated;
revoke all on table private.affiliate_provider_event_receipts from public,anon,authenticated;
grant usage on schema private to service_role;
-- Server-side reporting may read financial outcomes and receipt metadata; only
-- the postgres-owned RPC may mutate them.
grant select on public.affiliate_conversions,public.affiliate_commissions to service_role;
grant select on table private.affiliate_provider_ingress_allowlist,
  private.affiliate_provider_event_receipts to service_role;
create or replace function private.ingest_affiliate_conversion_v2(
  p_provider_id text,
  p_provider_event_id text,
  p_payload_sha256 bytea,
  p_click_ref text,
  p_external_conversion_id text,
  p_conversion_type text,
  p_conversion_status text,
  p_amount numeric,
  p_currency text,
  p_commission_amount numeric,
  p_commission_currency text,
  p_occurred_at timestamptz
)
returns table(outcome text, conversion_id uuid)
language plpgsql
security definer
set search_path = pg_catalog, private, public
as $function$
declare
  v_receipt_id uuid;
  v_existing_digest bytea;
  v_receipt_state text;
  v_existing_receipt_conversion_id uuid;
  v_workspace_id uuid;
  v_direction_id uuid;
  v_campaign_id uuid;
  v_offer_id uuid;
  v_workspace_offer_id uuid;
  v_click_id uuid;
  v_conversion_id uuid;
  v_existing_conversion public.affiliate_conversions%rowtype;
  v_existing_commission public.affiliate_commissions%rowtype;
  v_commission_status text;
begin
  if p_provider_id is null or p_provider_event_id is null
     or length(p_provider_event_id) not between 1 and 180
     or p_provider_event_id !~ '^[A-Za-z0-9_-]+$'
     or p_payload_sha256 is null or octet_length(p_payload_sha256) <> 32
     or p_click_ref is null or length(p_click_ref) not between 1 and 200
     or p_external_conversion_id is null
     or length(p_external_conversion_id) not between 1 and 180
     or p_external_conversion_id !~ '^[A-Za-z0-9_-]+$'
     or p_conversion_type is null or p_conversion_type not in ('lead','sale','trial','subscription','other')
     or p_conversion_status is null or p_conversion_status not in ('pending','approved','rejected','refunded')
     or (p_amount is null and p_conversion_type <> 'lead')
     or (p_amount is not null and (p_amount < 0 or p_amount::text in ('NaN','Infinity','-Infinity')))
     or p_currency is null or p_currency !~ '^[A-Z]{3}$'
     or p_occurred_at is null
     or (p_commission_amount is not null and (p_commission_amount < 0 or p_commission_amount::text in ('NaN','Infinity','-Infinity')))
     or (p_commission_amount is not null and (p_commission_currency is null or p_commission_currency !~ '^[A-Z]{3}$')) then
    raise exception 'affiliate_postback_invalid_payload';
  end if;

  if not exists (
    select 1 from private.affiliate_provider_ingress_allowlist a
    where a.provider_id=p_provider_id and a.enabled
  ) then raise exception 'affiliate_postback_provider_disabled'; end if;

  insert into private.affiliate_provider_event_receipts(provider_id,provider_event_id,payload_sha256)
  values (p_provider_id,p_provider_event_id,p_payload_sha256)
  on conflict(provider_id,provider_event_id) do nothing
  returning id into v_receipt_id;

  if v_receipt_id is null then
    select r.payload_sha256,r.state,r.conversion_id
      into v_existing_digest,v_receipt_state,v_existing_receipt_conversion_id
    from private.affiliate_provider_event_receipts r
    where r.provider_id=p_provider_id and r.provider_event_id=p_provider_event_id
    for update;
    if not found then raise exception 'affiliate_postback_receipt_resolution_failed'; end if;
    if v_existing_digest is distinct from p_payload_sha256 then
      return query select 'conflict'::text,v_existing_receipt_conversion_id;
      return;
    end if;
    if v_receipt_state='processed' then
      return query select 'duplicate'::text,v_existing_receipt_conversion_id;
      return;
    end if;
    raise exception 'affiliate_postback_receipt_incomplete';
  end if;

  -- Tenant and attribution are resolved from the click graph, never from payload.
  select cl.workspace_id,cl.direction_id,cl.campaign_id,cl.offer_id,
         cl.workspace_offer_id,cl.id
    into v_workspace_id,v_direction_id,v_campaign_id,v_offer_id,
         v_workspace_offer_id,v_click_id
  from public.affiliate_clicks cl
  join public.affiliate_campaigns ca
    on ca.id=cl.campaign_id and ca.workspace_id=cl.workspace_id
   and ca.direction_id=cl.direction_id and ca.workspace_offer_id=cl.workspace_offer_id
  join public.affiliate_workspace_offers wo
    on wo.id=cl.workspace_offer_id and wo.workspace_id=cl.workspace_id
   and wo.direction_id=cl.direction_id and wo.enrollment_status='approved'
  where cl.click_ref=p_click_ref and cl.is_test=false
  for share of cl, ca, wo;

  if not found or v_workspace_id is null then
    raise exception 'affiliate_postback_click_unresolved_or_workspace_mismatch';
  end if;

  select c.* into v_existing_conversion
  from public.affiliate_conversions c
  where c.source=p_provider_id and c.external_conversion_id=p_external_conversion_id
  for update;

  if found then
    v_conversion_id := v_existing_conversion.id;
    if v_existing_conversion.workspace_id is distinct from v_workspace_id
       or v_existing_conversion.click_id is distinct from v_click_id
       or v_existing_conversion.campaign_id is distinct from v_campaign_id
       or v_existing_conversion.offer_id is distinct from v_offer_id
       or v_existing_conversion.workspace_offer_id is distinct from v_workspace_offer_id
       or v_existing_conversion.direction_id is distinct from v_direction_id
       or v_existing_conversion.conversion_type is distinct from p_conversion_type
       or v_existing_conversion.amount is distinct from p_amount
       or v_existing_conversion.currency is distinct from p_currency then
      raise exception 'affiliate_postback_conversion_identity_conflict';
    end if;
    if v_existing_conversion.status is distinct from p_conversion_status then
      if not (
        (v_existing_conversion.status='pending' and p_conversion_status in ('approved','rejected','refunded'))
        or (v_existing_conversion.status='approved' and p_conversion_status='refunded')
      ) then raise exception 'affiliate_conversion_status_transition_invalid'; end if;
      update public.affiliate_conversions set status=p_conversion_status where id=v_conversion_id;
    end if;
  else
    insert into public.affiliate_conversions(
      workspace_id,direction_id,campaign_id,offer_id,workspace_offer_id,click_id,
      source,external_conversion_id,conversion_type,status,amount,currency,occurred_at
    ) values (
      v_workspace_id,v_direction_id,v_campaign_id,v_offer_id,v_workspace_offer_id,v_click_id,
      p_provider_id,p_external_conversion_id,p_conversion_type,p_conversion_status,
      p_amount,p_currency,p_occurred_at
    ) returning id into v_conversion_id;
  end if;

  if p_commission_amount is not null or exists (
    select 1 from public.affiliate_commissions c where c.conversion_id=v_conversion_id
  ) then
    v_commission_status := case p_conversion_status
      when 'pending' then 'pending' when 'approved' then 'approved'
      when 'rejected' then 'rejected' when 'refunded' then 'reversed' end;
    select c.* into v_existing_commission
    from public.affiliate_commissions c where c.conversion_id=v_conversion_id for update;
    if found then
      if v_existing_commission.workspace_id is distinct from v_workspace_id
         or v_existing_commission.direction_id is distinct from v_direction_id
         or v_existing_commission.offer_id is distinct from v_offer_id
         or v_existing_commission.workspace_offer_id is distinct from v_workspace_offer_id
         or (p_commission_amount is not null and v_existing_commission.amount is distinct from p_commission_amount)
         or (p_commission_amount is not null and v_existing_commission.currency is distinct from p_commission_currency) then
        raise exception 'affiliate_postback_commission_identity_conflict';
      end if;
      if v_existing_commission.status is distinct from v_commission_status then
        if not (
          (v_existing_commission.status='pending' and v_commission_status in ('approved','rejected','reversed'))
          or (v_existing_commission.status='approved' and v_commission_status='reversed')
        ) then raise exception 'affiliate_commission_status_transition_invalid'; end if;
        update public.affiliate_commissions set status=v_commission_status
        where id=v_existing_commission.id;
      end if;
    elsif p_commission_amount is not null then
      insert into public.affiliate_commissions(
        workspace_id,direction_id,offer_id,workspace_offer_id,conversion_id,amount,currency,status
      ) values (
        v_workspace_id,v_direction_id,v_offer_id,v_workspace_offer_id,v_conversion_id,
        p_commission_amount,p_commission_currency,v_commission_status
      );
    end if;
  end if;

  update private.affiliate_provider_event_receipts
  set state='processed',conversion_id=v_conversion_id,processed_at=now()
  where id=v_receipt_id;
  return query select 'accepted'::text,v_conversion_id;
end;
$function$;

alter function private.ingest_affiliate_conversion_v2(
  text,text,bytea,text,text,text,text,numeric,text,numeric,text,timestamptz
) owner to postgres;

revoke all on function private.ingest_affiliate_conversion_v2(
  text,text,bytea,text,text,text,text,numeric,text,numeric,text,timestamptz
) from public,anon,authenticated,service_role;

-- PostgREST exposes the public schema by default; this narrow wrapper lets the
-- server role call the private transaction without exposing private schema RPCs.
create or replace function public.ingest_affiliate_conversion_v2(
  p_provider_id text,
  p_provider_event_id text,
  p_payload_sha256 bytea,
  p_click_ref text,
  p_external_conversion_id text,
  p_conversion_type text,
  p_conversion_status text,
  p_amount numeric,
  p_currency text,
  p_commission_amount numeric,
  p_commission_currency text,
  p_occurred_at timestamptz
)
returns table(outcome text, conversion_id uuid)
language sql
security definer
set search_path = pg_catalog, private
as $wrapper$
  select * from private.ingest_affiliate_conversion_v2(
    $1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12
  );
$wrapper$;
alter function public.ingest_affiliate_conversion_v2(
  text,text,bytea,text,text,text,text,numeric,text,numeric,text,timestamptz
) owner to postgres;
revoke all on function public.ingest_affiliate_conversion_v2(
  text,text,bytea,text,text,text,text,numeric,text,numeric,text,timestamptz
) from public,anon,authenticated;
grant execute on function public.ingest_affiliate_conversion_v2(
  text,text,bytea,text,text,text,text,numeric,text,numeric,text,timestamptz
) to service_role;
