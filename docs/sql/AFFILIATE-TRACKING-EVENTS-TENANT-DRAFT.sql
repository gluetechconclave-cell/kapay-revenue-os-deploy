-- KAPAY Revenue OS — tracking-link and event tenant boundary.
-- REVIEW DRAFT ONLY. Apply only in disposable/staging after:
-- WORKSPACE-IDENTITY-CORE-DRAFT.sql and AFFILIATE-CAMPAIGN-CONTENT-TENANT-DRAFT.sql.
-- No live migration, grants, backfill or Production changes are performed here.
--
-- Every new tracking link must reference a workspace-owned campaign.
-- Existing unmapped rows remain NULL and invisible until explicit owner mapping.
-- Click/conversion rows are append-only server-ingested events. Browser writes are denied.

do $preflight$
begin
  if to_regclass('public.workspaces') is null
     or to_regclass('public.affiliate_campaigns') is null
     or to_regclass('public.affiliate_tracking_links') is null
     or to_regclass('public.affiliate_offers') is null
     or to_regclass('public.affiliate_clicks') is null
     or to_regclass('public.affiliate_conversions') is null then
    raise exception 'affiliate_tracking_event_prerequisites_missing';
  end if;
  if not exists(select 1 from information_schema.columns where table_schema='public' and table_name='affiliate_campaigns' and column_name='workspace_id')
     or not exists(select 1 from information_schema.columns where table_schema='public' and table_name='affiliate_tracking_links' and column_name='campaign_id')
     or not exists(select 1 from information_schema.columns where table_schema='public' and table_name='affiliate_offers' and column_name='direction_id')
     or not exists(select 1 from information_schema.columns where table_schema='public' and table_name='affiliate_clicks' and column_name='click_ref')
     or not exists(select 1 from information_schema.columns where table_schema='public' and table_name='affiliate_conversions' and column_name='click_id') then
    raise exception 'affiliate_tracking_event_columns_missing';
  end if;
  if not exists (
    select 1 from pg_constraint pc
    where pc.conrelid='public.affiliate_clicks'::regclass
      and pc.contype='u' and pg_get_constraintdef(pc.oid)='UNIQUE (click_ref)'
  ) and not exists (
    select 1 from pg_index i
    join pg_attribute a on a.attrelid=i.indrelid and a.attname='click_ref'
    where i.indrelid='public.affiliate_clicks'::regclass
      and i.indisunique and i.indpred is null and i.indnkeyatts=1
      and i.indkey[0]=a.attnum
  ) then
    raise exception 'affiliate_tracking_click_ref_must_be_globally_unique';
  end if;
end
$preflight$;

alter table public.affiliate_tracking_links add column if not exists workspace_id uuid;
alter table public.affiliate_clicks add column if not exists workspace_id uuid;
alter table public.affiliate_clicks add column if not exists tracking_link_id uuid;
alter table public.affiliate_conversions add column if not exists workspace_id uuid;
alter table public.affiliate_conversions add column if not exists idempotency_key text;

create unique index if not exists affiliate_tracking_links_workspace_id_id_uidx
  on public.affiliate_tracking_links(workspace_id,id);
create unique index if not exists affiliate_clicks_workspace_id_id_uidx
  on public.affiliate_clicks(workspace_id,id);

-- click_ref remains globally unique (verified by the preflight above); it is
-- the opaque provider callback locator when no trusted workspace is in payload.

alter table public.affiliate_conversions
  drop constraint if exists affiliate_conversions_offer_id_external_conversion_id_key;
create unique index if not exists affiliate_conversions_workspace_offer_external_uidx
  on public.affiliate_conversions(workspace_id,offer_id,external_conversion_id)
  where workspace_id is not null and external_conversion_id is not null;

do $constraints$
begin
  if not exists(select 1 from pg_constraint where conname='affiliate_tracking_links_workspace_id_fkey' and conrelid='public.affiliate_tracking_links'::regclass) then
    alter table public.affiliate_tracking_links add constraint affiliate_tracking_links_workspace_id_fkey
      foreign key(workspace_id) references public.workspaces(id) on delete restrict not valid;
  end if;
  if not exists(select 1 from pg_constraint where conname='affiliate_tracking_links_campaign_required' and conrelid='public.affiliate_tracking_links'::regclass) then
    alter table public.affiliate_tracking_links add constraint affiliate_tracking_links_campaign_required
      check(campaign_id is not null) not valid;
  end if;
  if exists(select 1 from pg_constraint where conname='affiliate_tracking_links_campaign_id_fkey' and conrelid='public.affiliate_tracking_links'::regclass) then
    alter table public.affiliate_tracking_links drop constraint affiliate_tracking_links_campaign_id_fkey;
  end if;
  alter table public.affiliate_tracking_links add constraint affiliate_tracking_links_campaign_id_fkey
    foreign key(campaign_id) references public.affiliate_campaigns(id) on delete restrict not valid;
  if not exists(select 1 from pg_constraint where conname='affiliate_tracking_links_campaign_same_workspace_fk' and conrelid='public.affiliate_tracking_links'::regclass) then
    alter table public.affiliate_tracking_links add constraint affiliate_tracking_links_campaign_same_workspace_fk
      foreign key(workspace_id,campaign_id)
      references public.affiliate_campaigns(workspace_id,id) not valid;
  end if;
  if not exists(select 1 from pg_constraint where conname='affiliate_clicks_workspace_id_fkey' and conrelid='public.affiliate_clicks'::regclass) then
    alter table public.affiliate_clicks add constraint affiliate_clicks_workspace_id_fkey
      foreign key(workspace_id) references public.workspaces(id) on delete restrict not valid;
  end if;
  if not exists(select 1 from pg_constraint where conname='affiliate_clicks_tracking_link_same_workspace_fk' and conrelid='public.affiliate_clicks'::regclass) then
    alter table public.affiliate_clicks add constraint affiliate_clicks_tracking_link_same_workspace_fk
      foreign key(workspace_id,tracking_link_id)
      references public.affiliate_tracking_links(workspace_id,id) not valid;
  end if;
  if not exists(select 1 from pg_constraint where conname='affiliate_clicks_campaign_same_workspace_fk' and conrelid='public.affiliate_clicks'::regclass) then
    alter table public.affiliate_clicks add constraint affiliate_clicks_campaign_same_workspace_fk
      foreign key(workspace_id,campaign_id)
      references public.affiliate_campaigns(workspace_id,id) not valid;
  end if;
  if not exists(select 1 from pg_constraint where conname='affiliate_conversions_workspace_id_fkey' and conrelid='public.affiliate_conversions'::regclass) then
    alter table public.affiliate_conversions add constraint affiliate_conversions_workspace_id_fkey
      foreign key(workspace_id) references public.workspaces(id) on delete restrict not valid;
  end if;
  if not exists(select 1 from pg_constraint where conname='affiliate_conversions_click_same_workspace_fk' and conrelid='public.affiliate_conversions'::regclass) then
    alter table public.affiliate_conversions add constraint affiliate_conversions_click_same_workspace_fk
      foreign key(workspace_id,click_id)
      references public.affiliate_clicks(workspace_id,id) not valid;
  end if;
  if not exists(select 1 from pg_constraint where conname='affiliate_conversions_campaign_same_workspace_fk' and conrelid='public.affiliate_conversions'::regclass) then
    alter table public.affiliate_conversions add constraint affiliate_conversions_campaign_same_workspace_fk
      foreign key(workspace_id,campaign_id)
      references public.affiliate_campaigns(workspace_id,id) not valid;
  end if;
  if not exists(select 1 from pg_constraint where conname='affiliate_conversions_idempotency_key_nonblank' and conrelid='public.affiliate_conversions'::regclass) then
    alter table public.affiliate_conversions add constraint affiliate_conversions_idempotency_key_nonblank
      check(idempotency_key is null or length(btrim(idempotency_key)) between 1 and 200) not valid;
  end if;
end
$constraints$;

create unique index if not exists affiliate_conversions_workspace_idempotency_uidx
  on public.affiliate_conversions(workspace_id,idempotency_key)
  where workspace_id is not null and idempotency_key is not null;

create index if not exists affiliate_tracking_links_workspace_campaign_idx
  on public.affiliate_tracking_links(workspace_id,campaign_id);
create index if not exists affiliate_clicks_workspace_link_time_idx
  on public.affiliate_clicks(workspace_id,tracking_link_id,clicked_at desc);
create index if not exists affiliate_conversions_workspace_click_time_idx
  on public.affiliate_conversions(workspace_id,click_id,occurred_at desc);

-- Derive tracking-link tenant and direction exclusively from its campaign.
-- A workspace-scoped link without a campaign is rejected. Legacy direction-only
-- links (both campaign_id and workspace_id NULL) remain compatible.
create or replace function private.derive_affiliate_tracking_link_workspace()
returns trigger
language plpgsql
security definer
set search_path=''
as $function$
declare
  v_workspace_id uuid;
  v_direction_id uuid;
  v_campaign_offer_id uuid;
  v_offer_direction_id uuid;
begin
  if new.campaign_id is null then
    raise exception 'affiliate_tracking_link_campaign_required';
  end if;

  select c.workspace_id,c.direction_id,c.offer_id
    into v_workspace_id,v_direction_id,v_campaign_offer_id
  from public.affiliate_campaigns c
  where c.id=new.campaign_id;

  if not found or v_workspace_id is null then
    raise exception 'affiliate_tracking_link_campaign_workspace_unresolved';
  end if;
  if new.direction_id is distinct from v_direction_id then
    raise exception 'affiliate_tracking_link_campaign_direction_mismatch';
  end if;
  if v_campaign_offer_id is not null and new.offer_id is not null
     and new.offer_id is distinct from v_campaign_offer_id then
    raise exception 'affiliate_tracking_link_campaign_offer_mismatch';
  end if;

  new.workspace_id := v_workspace_id;
  if v_campaign_offer_id is not null then
    new.offer_id := v_campaign_offer_id;
  end if;
  if new.offer_id is not null then
    select o.direction_id into v_offer_direction_id
    from public.affiliate_offers o
    where o.id=new.offer_id;
    if not found then
      raise exception 'affiliate_tracking_link_offer_unresolved';
    end if;
    if v_offer_direction_id is distinct from v_direction_id then
      raise exception 'affiliate_tracking_link_offer_direction_mismatch';
    end if;
  end if;
  return new;
end;
$function$;

revoke all on function private.derive_affiliate_tracking_link_workspace() from public,anon,authenticated;
drop trigger if exists affiliate_tracking_link_derive_workspace on public.affiliate_tracking_links;
create trigger affiliate_tracking_link_derive_workspace
  before insert or update of campaign_id,direction_id,workspace_id,offer_id
  on public.affiliate_tracking_links
  for each row execute function private.derive_affiliate_tracking_link_workspace();

-- Clicks are append-only, server-ingested events. The tracking link must be active.
-- Client-supplied tenant/direction/campaign/offer fields are overwritten from link.
create or replace function private.derive_affiliate_click_context()
returns trigger
language plpgsql
security definer
set search_path=''
as $function$
declare
  v_workspace_id uuid;
  v_direction_id uuid;
  v_campaign_id uuid;
  v_offer_id uuid;
  v_status text;
  v_source text;
  v_medium text;
  v_campaign text;
  v_content text;
  v_term text;
begin
  if tg_op <> 'INSERT' then
    raise exception 'affiliate_click_events_are_immutable';
  end if;
  if new.tracking_link_id is null then
    raise exception 'affiliate_click_tracking_link_required';
  end if;

  select l.workspace_id,l.direction_id,l.campaign_id,l.offer_id,l.status,
         l.source,l.medium,l.campaign,l.content,l.term
    into v_workspace_id,v_direction_id,v_campaign_id,v_offer_id,v_status,
         v_source,v_medium,v_campaign,v_content,v_term
  from public.affiliate_tracking_links l
  where l.id=new.tracking_link_id;

  if not found or v_workspace_id is null then
    raise exception 'affiliate_click_tracking_link_workspace_unresolved';
  end if;
  if v_status <> 'active' then
    raise exception 'affiliate_click_tracking_link_not_active';
  end if;

  new.workspace_id := v_workspace_id;
  new.direction_id := v_direction_id;
  new.campaign_id := v_campaign_id;
  new.offer_id := v_offer_id;
  new.source := v_source;
  new.medium := v_medium;
  new.campaign := v_campaign;
  new.content := v_content;
  new.term := v_term;
  new.is_test := false;
  new.clicked_at := pg_catalog.now();
  new.created_at := pg_catalog.now();
  if new.click_ref is null or length(btrim(new.click_ref))=0 then
    raise exception 'affiliate_click_ref_required';
  end if;
  return new;
end;
$function$;

revoke all on function private.derive_affiliate_click_context() from public,anon,authenticated;
drop trigger if exists affiliate_click_derive_context on public.affiliate_clicks;
create trigger affiliate_click_derive_context
  before insert or update or delete
  on public.affiliate_clicks
  for each row execute function private.derive_affiliate_click_context();

-- A conversion must be attributed to a previously captured click.
-- Tenant/direction/campaign/offer are never trusted from the callback payload.
create or replace function private.derive_affiliate_conversion_context()
returns trigger
language plpgsql
security definer
set search_path=''
as $function$
declare
  v_workspace_id uuid;
  v_direction_id uuid;
  v_campaign_id uuid;
  v_offer_id uuid;
begin
  if tg_op <> 'INSERT' then
    raise exception 'affiliate_conversion_events_are_immutable';
  end if;
  if new.click_id is null then
    raise exception 'affiliate_conversion_click_required';
  end if;
  if new.idempotency_key is null or length(btrim(new.idempotency_key))=0 then
    raise exception 'affiliate_conversion_idempotency_key_required';
  end if;

  select c.workspace_id,c.direction_id,c.campaign_id,c.offer_id
    into v_workspace_id,v_direction_id,v_campaign_id,v_offer_id
  from public.affiliate_clicks c
  where c.id=new.click_id;

  if not found or v_workspace_id is null then
    raise exception 'affiliate_conversion_click_workspace_unresolved';
  end if;

  new.workspace_id := v_workspace_id;
  new.direction_id := v_direction_id;
  new.campaign_id := v_campaign_id;
  new.offer_id := v_offer_id;
  new.created_at := pg_catalog.now();
  return new;
end;
$function$;

revoke all on function private.derive_affiliate_conversion_context() from public,anon,authenticated;
drop trigger if exists affiliate_conversion_derive_context on public.affiliate_conversions;
create trigger affiliate_conversion_derive_context
  before insert or update or delete
  on public.affiliate_conversions
  for each row execute function private.derive_affiliate_conversion_context();

-- Tenant policies are restrictive: legacy direction policies remain a second gate.
alter table public.affiliate_tracking_links enable row level security;
alter table public.affiliate_tracking_links force row level security;
alter table public.affiliate_clicks enable row level security;
alter table public.affiliate_clicks force row level security;
alter table public.affiliate_conversions enable row level security;
alter table public.affiliate_conversions force row level security;

drop policy if exists affiliate_tracking_links_workspace_member_select on public.affiliate_tracking_links;
create policy affiliate_tracking_links_workspace_member_select on public.affiliate_tracking_links
  as restrictive for select to authenticated
  using ((select private.is_workspace_member(workspace_id)));
drop policy if exists affiliate_tracking_links_workspace_writer_insert on public.affiliate_tracking_links;
create policy affiliate_tracking_links_workspace_writer_insert on public.affiliate_tracking_links
  as restrictive for insert to authenticated
  with check ((select private.can_write_workspace(workspace_id)));
drop policy if exists affiliate_tracking_links_workspace_writer_update on public.affiliate_tracking_links;
create policy affiliate_tracking_links_workspace_writer_update on public.affiliate_tracking_links
  as restrictive for update to authenticated
  using ((select private.can_write_workspace(workspace_id)))
  with check ((select private.can_write_workspace(workspace_id)));
drop policy if exists affiliate_tracking_links_workspace_writer_delete on public.affiliate_tracking_links;
create policy affiliate_tracking_links_workspace_writer_delete on public.affiliate_tracking_links
  as restrictive for delete to authenticated
  using ((select private.can_write_workspace(workspace_id)));

drop policy if exists affiliate_clicks_workspace_member_select on public.affiliate_clicks;
create policy affiliate_clicks_workspace_member_select on public.affiliate_clicks
  as restrictive for select to authenticated
  using ((select private.is_workspace_member(workspace_id)));
drop policy if exists affiliate_clicks_deny_browser_insert on public.affiliate_clicks;
create policy affiliate_clicks_deny_browser_insert on public.affiliate_clicks
  as restrictive for insert to authenticated with check (false);
drop policy if exists affiliate_clicks_deny_browser_update on public.affiliate_clicks;
create policy affiliate_clicks_deny_browser_update on public.affiliate_clicks
  as restrictive for update to authenticated using (false) with check (false);
drop policy if exists affiliate_clicks_deny_browser_delete on public.affiliate_clicks;
create policy affiliate_clicks_deny_browser_delete on public.affiliate_clicks
  as restrictive for delete to authenticated using (false);

drop policy if exists affiliate_conversions_workspace_member_select on public.affiliate_conversions;
create policy affiliate_conversions_workspace_member_select on public.affiliate_conversions
  as restrictive for select to authenticated
  using ((select private.is_workspace_member(workspace_id)));
drop policy if exists affiliate_conversions_deny_browser_insert on public.affiliate_conversions;
create policy affiliate_conversions_deny_browser_insert on public.affiliate_conversions
  as restrictive for insert to authenticated with check (false);
drop policy if exists affiliate_conversions_deny_browser_update on public.affiliate_conversions;
create policy affiliate_conversions_deny_browser_update on public.affiliate_conversions
  as restrictive for update to authenticated using (false) with check (false);
drop policy if exists affiliate_conversions_deny_browser_delete on public.affiliate_conversions;
create policy affiliate_conversions_deny_browser_delete on public.affiliate_conversions
  as restrictive for delete to authenticated using (false);

-- No data backfill, NOT NULL, constraint validation, grants or live application.
