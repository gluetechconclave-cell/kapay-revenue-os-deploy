-- KAPAY Revenue OS — affiliate campaign/content tenant boundary (REVIEW DRAFT ONLY).
-- Apply only after WORKSPACE-IDENTITY-CORE-DRAFT.sql in a disposable/staging DB.
-- No legacy ownership backfill is performed. Existing rows remain workspace_id NULL
-- and are intentionally invisible under the restrictive policies until mapped.
-- offer_id is deliberately NOT tenant-scoped: affiliate_offers has no verified
-- workspace ownership contract and remains behind its existing direction policy.

do $preflight$
begin
  if to_regclass('public.workspaces') is null
     or to_regclass('public.affiliate_campaigns') is null
     or to_regclass('public.affiliate_content') is null then
    raise exception 'affiliate_campaign_content_prerequisites_missing';
  end if;
  if not exists (select 1 from information_schema.columns where table_schema='public' and table_name='affiliate_campaigns' and column_name='direction_id')
     or not exists (select 1 from information_schema.columns where table_schema='public' and table_name='affiliate_content' and column_name='campaign_id') then
    raise exception 'affiliate_campaign_content_parent_columns_missing';
  end if;
end
$preflight$;

alter table public.affiliate_campaigns add column if not exists workspace_id uuid;
alter table public.affiliate_content add column if not exists workspace_id uuid;

create unique index if not exists affiliate_campaigns_workspace_id_id_uidx
  on public.affiliate_campaigns(workspace_id,id);

do $constraints$
begin
  if not exists (select 1 from pg_constraint where conname='affiliate_campaigns_workspace_id_fkey' and conrelid='public.affiliate_campaigns'::regclass) then
    alter table public.affiliate_campaigns add constraint affiliate_campaigns_workspace_id_fkey
      foreign key(workspace_id) references public.workspaces(id) on delete restrict not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='affiliate_content_workspace_id_fkey' and conrelid='public.affiliate_content'::regclass) then
    alter table public.affiliate_content add constraint affiliate_content_workspace_id_fkey
      foreign key(workspace_id) references public.workspaces(id) on delete restrict not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='affiliate_content_campaign_same_workspace_fk' and conrelid='public.affiliate_content'::regclass) then
    alter table public.affiliate_content add constraint affiliate_content_campaign_same_workspace_fk
      foreign key(workspace_id,campaign_id)
      references public.affiliate_campaigns(workspace_id,id) not valid;
  end if;
end
$constraints$;

create index if not exists affiliate_campaigns_workspace_direction_idx
  on public.affiliate_campaigns(workspace_id,direction_id);
create index if not exists affiliate_content_workspace_campaign_idx
  on public.affiliate_content(workspace_id,campaign_id);

-- When content is attached to a campaign, workspace and direction are derived
-- from that campaign. Client-supplied workspace_id is never trusted.
-- Content without campaign_id must provide a workspace_id and is still gated by
-- active membership plus the existing direction policy.
create or replace function private.derive_affiliate_content_workspace()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_workspace_id uuid;
  v_direction_id uuid;
begin
  if new.campaign_id is not null then
    select c.workspace_id,c.direction_id
      into v_workspace_id,v_direction_id
    from public.affiliate_campaigns c
    where c.id=new.campaign_id;

    if not found or v_workspace_id is null then
      raise exception 'affiliate_content_campaign_workspace_unresolved';
    end if;
    if new.direction_id is distinct from v_direction_id then
      raise exception 'affiliate_content_campaign_direction_mismatch';
    end if;
    new.workspace_id := v_workspace_id;
  elsif new.workspace_id is null then
    raise exception 'affiliate_content_workspace_required_without_campaign';
  end if;
  return new;
end;
$function$;

revoke all on function private.derive_affiliate_content_workspace() from public,anon,authenticated;
drop trigger if exists affiliate_content_derive_workspace on public.affiliate_content;
create trigger affiliate_content_derive_workspace
  before insert or update of campaign_id,direction_id,workspace_id
  on public.affiliate_content
  for each row execute function private.derive_affiliate_content_workspace();

-- Preserve existing direction policies as a second authorization gate.
-- Restrictive workspace policies intersect with permissive legacy policies.
alter table public.affiliate_campaigns enable row level security;
alter table public.affiliate_campaigns force row level security;
alter table public.affiliate_content enable row level security;
alter table public.affiliate_content force row level security;

drop policy if exists affiliate_campaigns_workspace_member_select on public.affiliate_campaigns;
create policy affiliate_campaigns_workspace_member_select on public.affiliate_campaigns
  as restrictive for select to authenticated
  using ((select private.is_workspace_member(workspace_id)));
drop policy if exists affiliate_campaigns_workspace_writer_insert on public.affiliate_campaigns;
create policy affiliate_campaigns_workspace_writer_insert on public.affiliate_campaigns
  as restrictive for insert to authenticated
  with check ((select private.can_write_workspace(workspace_id)));
drop policy if exists affiliate_campaigns_workspace_writer_update on public.affiliate_campaigns;
create policy affiliate_campaigns_workspace_writer_update on public.affiliate_campaigns
  as restrictive for update to authenticated
  using ((select private.can_write_workspace(workspace_id)))
  with check ((select private.can_write_workspace(workspace_id)));
drop policy if exists affiliate_campaigns_workspace_writer_delete on public.affiliate_campaigns;
create policy affiliate_campaigns_workspace_writer_delete on public.affiliate_campaigns
  as restrictive for delete to authenticated
  using ((select private.can_write_workspace(workspace_id)));

drop policy if exists affiliate_content_workspace_member_select on public.affiliate_content;
create policy affiliate_content_workspace_member_select on public.affiliate_content
  as restrictive for select to authenticated
  using ((select private.is_workspace_member(workspace_id)));
drop policy if exists affiliate_content_workspace_writer_insert on public.affiliate_content;
create policy affiliate_content_workspace_writer_insert on public.affiliate_content
  as restrictive for insert to authenticated
  with check ((select private.can_write_workspace(workspace_id)));
drop policy if exists affiliate_content_workspace_writer_update on public.affiliate_content;
create policy affiliate_content_workspace_writer_update on public.affiliate_content
  as restrictive for update to authenticated
  using ((select private.can_write_workspace(workspace_id)))
  with check ((select private.can_write_workspace(workspace_id)));
drop policy if exists affiliate_content_workspace_writer_delete on public.affiliate_content;
create policy affiliate_content_workspace_writer_delete on public.affiliate_content
  as restrictive for delete to authenticated
  using ((select private.can_write_workspace(workspace_id)));

-- No grants, backfill, NOT NULL, or constraint validation are performed here.
