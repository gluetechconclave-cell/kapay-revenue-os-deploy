-- KAPAY Revenue OS — enrollment-aware affiliate tracking chain.
-- REVIEW DRAFT ONLY. Depends on workspace identity, campaign/content tenant,
-- catalogue/workspace enrollment, and base tracking-event drafts.
-- No live migration, backfill, secret, provider or Production change is performed.
--
-- Canonical attribution: campaign -> approved workspace enrollment -> tracking
-- link -> immutable click. Legacy offer_id columns are retained for history only.

do $preflight$
declare v_required record;
begin
  if to_regclass('public.workspaces') is null
     or to_regclass('public.affiliate_campaigns') is null
     or to_regclass('public.affiliate_workspace_offers') is null
     or to_regclass('public.affiliate_tracking_links') is null
     or to_regclass('public.affiliate_clicks') is null then
    raise exception 'affiliate_enrollment_tracking_prerequisites_missing';
  end if;
  for v_required in
    select * from (values
      ('affiliate_campaigns','workspace_id'),('affiliate_campaigns','direction_id'),
      ('affiliate_campaigns','workspace_offer_id'),
      ('affiliate_workspace_offers','workspace_id'),('affiliate_workspace_offers','direction_id'),
      ('affiliate_workspace_offers','enrollment_status'),
      ('affiliate_tracking_links','id'),('affiliate_tracking_links','campaign_id'),
      ('affiliate_tracking_links','direction_id'),('affiliate_tracking_links','status'),
      ('affiliate_clicks','id'),('affiliate_clicks','click_ref'),
      ('affiliate_clicks','is_test'),('affiliate_clicks','tracking_link_id')
    ) as required(table_name,column_name)
  loop
    if not exists(select 1 from information_schema.columns c
      where c.table_schema='public' and c.table_name=v_required.table_name
        and c.column_name=v_required.column_name) then
      raise exception 'affiliate_enrollment_tracking_column_missing: %.%',
        v_required.table_name,v_required.column_name;
    end if;
  end loop;
  if not exists (
    select 1 from pg_constraint pc where pc.conrelid='public.affiliate_clicks'::regclass
      and pc.contype='u' and pg_get_constraintdef(pc.oid)='UNIQUE (click_ref)'
  ) and not exists (
    select 1 from pg_index i join pg_attribute a
      on a.attrelid=i.indrelid and a.attname='click_ref'
    where i.indrelid='public.affiliate_clicks'::regclass and i.indisunique
      and i.indpred is null and i.indnkeyatts=1 and i.indkey[0]=a.attnum
  ) then
    raise exception 'affiliate_tracking_click_ref_must_be_globally_unique';
  end if;
end
$preflight$;

alter table public.affiliate_tracking_links add column if not exists workspace_id uuid;
alter table public.affiliate_tracking_links add column if not exists workspace_offer_id uuid;
alter table public.affiliate_clicks add column if not exists workspace_id uuid;
alter table public.affiliate_clicks add column if not exists workspace_offer_id uuid;
alter table public.affiliate_clicks add column if not exists tracking_link_id uuid;

-- These keys make tenant + direction + enrollment identity enforceable by FK.
create unique index if not exists affiliate_campaigns_workspace_binding_uidx
  on public.affiliate_campaigns(workspace_id,id,direction_id,workspace_offer_id);
create unique index if not exists affiliate_tracking_links_workspace_binding_uidx
  on public.affiliate_tracking_links(workspace_id,id,direction_id,campaign_id,workspace_offer_id);
create unique index if not exists affiliate_clicks_workspace_binding_uidx
  on public.affiliate_clicks(workspace_id,id,direction_id,campaign_id,workspace_offer_id);

do $constraints$
begin
  if not exists(select 1 from pg_constraint where conname='affiliate_tracking_links_enrollment_campaign_fk' and conrelid='public.affiliate_tracking_links'::regclass) then
    alter table public.affiliate_tracking_links add constraint affiliate_tracking_links_enrollment_campaign_fk
      foreign key(workspace_id,campaign_id,direction_id,workspace_offer_id)
      references public.affiliate_campaigns(workspace_id,id,direction_id,workspace_offer_id)
      on delete restrict not valid;
  end if;
  if not exists(select 1 from pg_constraint where conname='affiliate_tracking_links_enrollment_fk' and conrelid='public.affiliate_tracking_links'::regclass) then
    alter table public.affiliate_tracking_links add constraint affiliate_tracking_links_enrollment_fk
      foreign key(workspace_id,direction_id,workspace_offer_id)
      references public.affiliate_workspace_offers(workspace_id,direction_id,id)
      on delete restrict not valid;
  end if;
  if not exists(select 1 from pg_constraint where conname='affiliate_clicks_enrollment_link_fk' and conrelid='public.affiliate_clicks'::regclass) then
    alter table public.affiliate_clicks add constraint affiliate_clicks_enrollment_link_fk
      foreign key(workspace_id,tracking_link_id,direction_id,campaign_id,workspace_offer_id)
      references public.affiliate_tracking_links(workspace_id,id,direction_id,campaign_id,workspace_offer_id)
      on delete restrict not valid;
  end if;
end
$constraints$;

create index if not exists affiliate_tracking_links_workspace_enrollment_idx
  on public.affiliate_tracking_links(workspace_id,direction_id,workspace_offer_id);
create index if not exists affiliate_clicks_workspace_enrollment_time_idx
  on public.affiliate_clicks(workspace_id,direction_id,workspace_offer_id,clicked_at desc);

-- The campaign is the only trusted source for tenant, direction and enrollment.
create or replace function private.derive_enrollment_tracking_link()
returns trigger language plpgsql security definer set search_path=''
as $function$
declare v_workspace_id uuid; v_direction_id uuid; v_workspace_offer_id uuid; v_enrollment_status text;
begin
  if new.campaign_id is null then raise exception 'affiliate_tracking_link_campaign_required'; end if;
  select c.workspace_id,c.direction_id,c.workspace_offer_id,w.enrollment_status
    into v_workspace_id,v_direction_id,v_workspace_offer_id,v_enrollment_status
  from public.affiliate_campaigns c
  join public.affiliate_workspace_offers w
    on w.id=c.workspace_offer_id and w.workspace_id=c.workspace_id
   and w.direction_id=c.direction_id
  where c.id=new.campaign_id
  for share of c,w;
  if not found or v_workspace_id is null or v_workspace_offer_id is null then
    raise exception 'affiliate_tracking_link_enrollment_unresolved';
  end if;
  if v_enrollment_status <> 'approved' then
    raise exception 'affiliate_tracking_link_enrollment_not_approved';
  end if;
  if new.direction_id is distinct from v_direction_id then
    raise exception 'affiliate_tracking_link_direction_mismatch';
  end if;
  new.workspace_id := v_workspace_id;
  new.direction_id := v_direction_id;
  new.workspace_offer_id := v_workspace_offer_id;
  return new;
end;
$function$;
revoke all on function private.derive_enrollment_tracking_link() from public,anon,authenticated;
drop trigger if exists affiliate_tracking_link_derive_enrollment on public.affiliate_tracking_links;
create trigger affiliate_tracking_link_derive_enrollment
  before insert or update of campaign_id,direction_id,workspace_id,workspace_offer_id
  on public.affiliate_tracking_links for each row
  execute function private.derive_enrollment_tracking_link();

-- A click is an immutable server-ingested event. Request-supplied attribution
-- fields are overwritten from the active tracking link.
create or replace function private.derive_enrollment_click_context()
returns trigger language plpgsql security definer set search_path=''
as $function$
declare
  v_workspace_id uuid; v_direction_id uuid; v_campaign_id uuid;
  v_workspace_offer_id uuid; v_status text;
  v_source text; v_medium text; v_campaign text; v_content text; v_term text;
begin
  if tg_op <> 'INSERT' then raise exception 'affiliate_click_events_are_immutable'; end if;
  if new.tracking_link_id is null then raise exception 'affiliate_click_tracking_link_required'; end if;
  select l.workspace_id,l.direction_id,l.campaign_id,l.workspace_offer_id,l.status,
         l.source,l.medium,l.campaign,l.content,l.term
    into v_workspace_id,v_direction_id,v_campaign_id,v_workspace_offer_id,v_status,
         v_source,v_medium,v_campaign,v_content,v_term
  from public.affiliate_tracking_links l where l.id=new.tracking_link_id for share;
  if not found or v_workspace_id is null or v_workspace_offer_id is null then
    raise exception 'affiliate_click_enrollment_unresolved';
  end if;
  if v_status <> 'active' then raise exception 'affiliate_click_tracking_link_not_active'; end if;
  new.workspace_id := v_workspace_id;
  new.direction_id := v_direction_id;
  new.campaign_id := v_campaign_id;
  new.workspace_offer_id := v_workspace_offer_id;
  new.source := v_source; new.medium := v_medium; new.campaign := v_campaign;
  new.content := v_content; new.term := v_term;
  new.is_test := false;
  new.clicked_at := pg_catalog.now();
  new.created_at := pg_catalog.now();
  if new.click_ref is null or length(btrim(new.click_ref))=0 then
    raise exception 'affiliate_click_ref_required';
  end if;
  return new;
end;
$function$;
revoke all on function private.derive_enrollment_click_context() from public,anon,authenticated;
drop trigger if exists affiliate_click_derive_enrollment on public.affiliate_clicks;
create trigger affiliate_click_derive_enrollment
  before insert or update or delete on public.affiliate_clicks
  for each row execute function private.derive_enrollment_click_context();

-- Workspace identity is derived server-side; only workspace members can read.
alter table public.affiliate_tracking_links enable row level security;
alter table public.affiliate_tracking_links force row level security;
alter table public.affiliate_clicks enable row level security;
alter table public.affiliate_clicks force row level security;

drop policy if exists affiliate_tracking_links_enrollment_member_read on public.affiliate_tracking_links;
create policy affiliate_tracking_links_enrollment_member_read on public.affiliate_tracking_links
  as restrictive for select to authenticated using ((select private.is_workspace_member(workspace_id)));
drop policy if exists affiliate_clicks_enrollment_member_read on public.affiliate_clicks;
create policy affiliate_clicks_enrollment_member_read on public.affiliate_clicks
  as restrictive for select to authenticated using ((select private.is_workspace_member(workspace_id)));

-- Browser writes remain denied for click events; link writes are workspace-scoped.
drop policy if exists affiliate_clicks_enrollment_deny_browser_insert on public.affiliate_clicks;
create policy affiliate_clicks_enrollment_deny_browser_insert on public.affiliate_clicks
  as restrictive for insert to authenticated with check(false);
drop policy if exists affiliate_clicks_enrollment_deny_browser_update on public.affiliate_clicks;
create policy affiliate_clicks_enrollment_deny_browser_update on public.affiliate_clicks
  as restrictive for update to authenticated using(false) with check(false);
drop policy if exists affiliate_clicks_enrollment_deny_browser_delete on public.affiliate_clicks;
create policy affiliate_clicks_enrollment_deny_browser_delete on public.affiliate_clicks
  as restrictive for delete to authenticated using(false);


-- Replace legacy triggers from AFFILIATE-TRACKING-EVENTS-TENANT-DRAFT.
-- The previous functions required affiliate_offers to be workspace-owned and
-- rejected every conversion UPDATE, which is incompatible with the enrollment
-- model and status lifecycle.
drop trigger if exists affiliate_tracking_link_derive_workspace on public.affiliate_tracking_links;
drop trigger if exists affiliate_click_derive_context on public.affiliate_clicks;
drop trigger if exists affiliate_conversion_derive_context on public.affiliate_conversions;

alter table public.affiliate_conversions add column if not exists workspace_offer_id uuid;
create unique index if not exists affiliate_conversions_workspace_binding_uidx
  on public.affiliate_conversions(workspace_id,id,direction_id,workspace_offer_id);

do $conversion_constraints$
begin
  if not exists(select 1 from pg_constraint where conname='affiliate_conversions_enrollment_fk' and conrelid='public.affiliate_conversions'::regclass) then
    alter table public.affiliate_conversions add constraint affiliate_conversions_enrollment_fk
      foreign key(workspace_id,direction_id,workspace_offer_id)
      references public.affiliate_workspace_offers(workspace_id,direction_id,id) not valid;
  end if;
  if not exists(select 1 from pg_constraint where conname='affiliate_conversions_click_enrollment_fk' and conrelid='public.affiliate_conversions'::regclass) then
    alter table public.affiliate_conversions add constraint affiliate_conversions_click_enrollment_fk
      foreign key(workspace_id,click_id,direction_id,campaign_id,workspace_offer_id)
      references public.affiliate_clicks(workspace_id,id,direction_id,campaign_id,workspace_offer_id) not valid;
  end if;
end
$conversion_constraints$;

-- Conversion identity is immutable; only the documented lifecycle status may
-- advance. The privileged atomic RPC performs these updates; browser writes stay
-- denied by the restrictive policies from the base tracking draft.
create or replace function private.derive_enrollment_conversion_context()
returns trigger language plpgsql security definer set search_path=''
as $function$
declare
  v_workspace_id uuid; v_direction_id uuid; v_campaign_id uuid;
  v_offer_id uuid; v_workspace_offer_id uuid;
begin
  if tg_op='DELETE' then raise exception 'affiliate_conversion_events_are_immutable'; end if;
  if tg_op='INSERT' then
    if new.click_id is null then raise exception 'affiliate_conversion_click_required'; end if;
    select cl.workspace_id,cl.direction_id,cl.campaign_id,cl.offer_id,cl.workspace_offer_id
      into v_workspace_id,v_direction_id,v_campaign_id,v_offer_id,v_workspace_offer_id
    from public.affiliate_clicks cl
    join public.affiliate_campaigns ca
      on ca.id=cl.campaign_id and ca.workspace_id=cl.workspace_id
     and ca.direction_id=cl.direction_id and ca.workspace_offer_id=cl.workspace_offer_id
    join public.affiliate_workspace_offers wo
      on wo.id=cl.workspace_offer_id and wo.workspace_id=cl.workspace_id
     and wo.direction_id=cl.direction_id and wo.enrollment_status='approved'
    where cl.id=new.click_id and cl.is_test=false
    for share of cl,ca,wo;
    if not found then raise exception 'affiliate_conversion_click_enrollment_unresolved'; end if;
    new.workspace_id:=v_workspace_id;
    new.direction_id:=v_direction_id;
    new.campaign_id:=v_campaign_id;
    new.offer_id:=v_offer_id;
    new.workspace_offer_id:=v_workspace_offer_id;
    new.created_at:=pg_catalog.now();
    return new;
  end if;

  if new.workspace_id is distinct from old.workspace_id
     or new.direction_id is distinct from old.direction_id
     or new.campaign_id is distinct from old.campaign_id
     or new.offer_id is distinct from old.offer_id
     or new.workspace_offer_id is distinct from old.workspace_offer_id
     or new.click_id is distinct from old.click_id
     or new.source is distinct from old.source
     or new.external_conversion_id is distinct from old.external_conversion_id
     or new.conversion_type is distinct from old.conversion_type
     or new.amount is distinct from old.amount
     or new.currency is distinct from old.currency
     or new.occurred_at is distinct from old.occurred_at then
    raise exception 'affiliate_conversion_identity_immutable';
  end if;
  if new.status is distinct from old.status and not (
    (old.status='pending' and new.status in ('approved','rejected','refunded'))
    or (old.status='approved' and new.status='refunded')
  ) then
    raise exception 'affiliate_conversion_status_transition_invalid';
  end if;
  return new;
end;
$function$;
revoke all on function private.derive_enrollment_conversion_context() from public,anon,authenticated;
create trigger affiliate_conversion_derive_enrollment
  before insert or update or delete on public.affiliate_conversions
  for each row execute function private.derive_enrollment_conversion_context();
