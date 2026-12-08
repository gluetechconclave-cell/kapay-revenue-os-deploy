-- KAPAY Revenue OS — affiliate callback inbox / idempotency draft.
-- REVIEW ONLY. Requires workspace identity + affiliate tracking tenant drafts.
-- Do not apply to Production. No raw callback bodies or secrets are stored.
-- The Edge Function must authenticate provider-native signatures before calling
-- the service-only RPC below. workspace_id is derived from click_ref in DB.

do $preflight$
begin
  if to_regclass('public.workspaces') is null
     or to_regclass('public.affiliate_clicks') is null
     or to_regclass('public.affiliate_conversions') is null then
    raise exception 'affiliate_webhook_inbox_prerequisites_missing';
  end if;
  if to_regnamespace('private') is null then
    raise exception 'affiliate_webhook_private_schema_missing';
  end if;
  if not exists(select 1 from information_schema.columns where table_schema='public' and table_name='affiliate_clicks' and column_name='workspace_id')
     or not exists(select 1 from information_schema.columns where table_schema='public' and table_name='affiliate_clicks' and column_name='click_ref')
     or not exists(select 1 from information_schema.columns where table_schema='public' and table_name='affiliate_conversions' and column_name='workspace_id') then
    raise exception 'affiliate_webhook_tenant_columns_missing';
  end if;
end
$preflight$;

create table if not exists public.affiliate_webhook_inbox (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null,
  click_id uuid not null,
  provider_key text not null check (provider_key ~ '^[a-z0-9][a-z0-9_-]{1,39}$'),
  external_event_id text not null check (length(btrim(external_event_id)) between 1 and 200),
  body_sha256 text not null check (body_sha256 ~ '^[a-f0-9]{64}$'),
  event_type text not null check (length(btrim(event_type)) between 1 and 80),
  provider_occurred_at timestamptz,
  state text not null default 'received'
    check (state in ('received','processing','processed','rejected','quarantined')),
  received_at timestamptz not null default now(),
  processed_at timestamptz,
  failure_code text,
  unique(provider_key, external_event_id),
  unique(workspace_id, id),
  foreign key(workspace_id) references public.workspaces(id) on delete restrict,
  foreign key(workspace_id, click_id)
    references public.affiliate_clicks(workspace_id, id) on delete restrict
);

create index if not exists affiliate_webhook_inbox_workspace_received_idx
  on public.affiliate_webhook_inbox(workspace_id, received_at desc);
create index if not exists affiliate_webhook_inbox_pending_idx
  on public.affiliate_webhook_inbox(state, received_at)
  where state in ('received','processing');

-- Conflicting reuse of an event identity is preserved as a digest-only security
-- incident. Never overwrite the first accepted digest or silently reprocess it.
create table if not exists public.affiliate_webhook_conflicts (
  id uuid primary key default gen_random_uuid(),
  provider_key text not null,
  external_event_id text not null,
  accepted_body_sha256 text not null check (accepted_body_sha256 ~ '^[a-f0-9]{64}$'),
  conflicting_body_sha256 text not null check (conflicting_body_sha256 ~ '^[a-f0-9]{64}$'),
  observed_at timestamptz not null default now(),
  unique(provider_key, external_event_id, conflicting_body_sha256)
);

-- State changes are constrained; terminal states cannot be reopened.
create or replace function private.guard_affiliate_webhook_state()
returns trigger
language plpgsql
set search_path=''
as $function$
begin
  if (new.provider_key,new.external_event_id,new.body_sha256,new.workspace_id,new.click_id)
     is distinct from
     (old.provider_key,old.external_event_id,old.body_sha256,old.workspace_id,old.click_id) then
    raise exception 'affiliate_webhook_identity_is_immutable';
  end if;
  if new.state is distinct from old.state and not (
    (old.state='received' and new.state in ('processing','rejected','quarantined'))
    or (old.state='processing' and new.state in ('processed','rejected','quarantined'))
  ) then
    raise exception 'affiliate_webhook_state_transition_invalid';
  end if;
  if old.state in ('processed','rejected','quarantined') and new.state is distinct from old.state then
    raise exception 'affiliate_webhook_terminal_state';
  end if;
  if new.state='processed' and new.processed_at is null then
    raise exception 'affiliate_webhook_processed_at_required';
  end if;
  return new;
end;
$function$;

drop trigger if exists affiliate_webhook_state_guard on public.affiliate_webhook_inbox;
create trigger affiliate_webhook_state_guard
before update on public.affiliate_webhook_inbox
for each row execute function private.guard_affiliate_webhook_state();

-- The only ingestion entry point. It accepts a verified digest, never raw body,
-- never workspace_id, and resolves the click and tenant server-side.
create or replace function private.receive_affiliate_webhook_event(
  p_provider_key text,
  p_external_event_id text,
  p_body_sha256 text,
  p_event_type text,
  p_click_ref text,
  p_provider_occurred_at timestamptz default null
)
returns table(outcome text, inbox_id uuid, resolved_workspace_id uuid)
language plpgsql
security definer
set search_path=''
as $function$
declare
  v_workspace_id uuid;
  v_click_id uuid;
  v_existing public.affiliate_webhook_inbox%rowtype;
  v_new_id uuid;
begin
  if p_provider_key is null or p_provider_key !~ '^[a-z0-9][a-z0-9_-]{1,39} or length(btrim(p_external_event_id)) not between 1 and 200
     or p_body_sha256 is null or p_body_sha256 !~ '^[a-f0-9]{64}
     or p_event_type is null or length(btrim(p_event_type)) not between 1 and 80
     or p_click_ref is null or length(btrim(p_click_ref)) not between 1 and 200 then
    raise exception 'affiliate_webhook_payload_invalid';
  end if;

  select c.workspace_id,c.id into v_workspace_id,v_click_id
  from public.affiliate_clicks c
  where c.click_ref=p_click_ref
  order by c.created_at desc
  limit 2;

  if not found or v_workspace_id is null then
    return query select 'unmatched_click'::text,null::uuid,null::uuid;
    return;
  end if;

  -- A click_ref must resolve uniquely; ambiguous legacy references fail closed.
  if (select count(*) from public.affiliate_clicks c where c.click_ref=p_click_ref) <> 1 then
    return query select 'ambiguous_click'::text,null::uuid,null::uuid;
    return;
  end if;

  insert into public.affiliate_webhook_inbox(
    workspace_id,click_id,provider_key,external_event_id,body_sha256,event_type,provider_occurred_at
  ) values (
    v_workspace_id,v_click_id,p_provider_key,p_external_event_id,p_body_sha256,p_event_type,p_provider_occurred_at
  )
  on conflict(provider_key,external_event_id) do nothing
  returning id into v_new_id;

  if v_new_id is not null then
    return query select 'accepted'::text,v_new_id,v_workspace_id;
    return;
  end if;

  select i.* into v_existing
  from public.affiliate_webhook_inbox i
  where i.provider_key=p_provider_key and i.external_event_id=p_external_event_id
  for update;

  if v_existing.body_sha256=p_body_sha256
     and v_existing.workspace_id=v_workspace_id
     and v_existing.click_id=v_click_id then
    return query select 'duplicate'::text,v_existing.id,v_existing.workspace_id;
    return;
  end if;

  insert into public.affiliate_webhook_conflicts(
    provider_key,external_event_id,accepted_body_sha256,conflicting_body_sha256
  ) values (
    p_provider_key,p_external_event_id,v_existing.body_sha256,p_body_sha256
  ) on conflict do nothing;

  if v_existing.state in ('received','processing') then
    update public.affiliate_webhook_inbox
    set state='quarantined',failure_code='event_identity_payload_conflict'
    where id=v_existing.id;
  end if;

  return query select 'conflict_quarantined'::text,v_existing.id,v_existing.workspace_id;
end;
$function$;

revoke all on function private.receive_affiliate_webhook_event(text,text,text,text,text,timestamptz) from public,anon,authenticated;
-- Grant only to service_role in the isolated deployment migration after confirming
-- the Supabase role exists and reviewing the deployed Edge Function trust boundary.
-- Do not grant to authenticated/anon or call this RPC from the browser.

alter table public.affiliate_webhook_inbox enable row level security;
alter table public.affiliate_webhook_inbox force row level security;
alter table public.affiliate_webhook_conflicts enable row level security;
alter table public.affiliate_webhook_conflicts force row level security;
-- No browser policies or grants: default deny. Operator reporting should use a
-- separately reviewed, redacted view/RPC after tenant rollout.

     or p_external_event_id is null or length(btrim(p_external_event_id)) not between 1 and 200
     or p_body_sha256 !~ '^[a-f0-9]{64}$'
     or p_event_type is null or length(btrim(p_event_type)) not between 1 and 80
     or p_click_ref is null or length(btrim(p_click_ref)) not between 1 and 200 then
    raise exception 'affiliate_webhook_payload_invalid';
  end if;

  select c.workspace_id,c.id into v_workspace_id,v_click_id
  from public.affiliate_clicks c
  where c.click_ref=p_click_ref
  order by c.created_at desc
  limit 2;

  if not found or v_workspace_id is null then
    return query select 'unmatched_click'::text,null::uuid,null::uuid;
    return;
  end if;

  -- A click_ref must resolve uniquely; ambiguous legacy references fail closed.
  if (select count(*) from public.affiliate_clicks c where c.click_ref=p_click_ref) <> 1 then
    return query select 'ambiguous_click'::text,null::uuid,null::uuid;
    return;
  end if;

  insert into public.affiliate_webhook_inbox(
    workspace_id,click_id,provider_key,external_event_id,body_sha256,event_type,provider_occurred_at
  ) values (
    v_workspace_id,v_click_id,p_provider_key,p_external_event_id,p_body_sha256,p_event_type,p_provider_occurred_at
  )
  on conflict(provider_key,external_event_id) do nothing
  returning id into v_new_id;

  if v_new_id is not null then
    return query select 'accepted'::text,v_new_id,v_workspace_id;
    return;
  end if;

  select i.* into v_existing
  from public.affiliate_webhook_inbox i
  where i.provider_key=p_provider_key and i.external_event_id=p_external_event_id
  for update;

  if v_existing.body_sha256=p_body_sha256
     and v_existing.workspace_id=v_workspace_id
     and v_existing.click_id=v_click_id then
    return query select 'duplicate'::text,v_existing.id,v_existing.workspace_id;
    return;
  end if;

  insert into public.affiliate_webhook_conflicts(
    provider_key,external_event_id,accepted_body_sha256,conflicting_body_sha256
  ) values (
    p_provider_key,p_external_event_id,v_existing.body_sha256,p_body_sha256
  ) on conflict do nothing;

  if v_existing.state in ('received','processing') then
    update public.affiliate_webhook_inbox
    set state='quarantined',failure_code='event_identity_payload_conflict'
    where id=v_existing.id;
  end if;

  return query select 'conflict_quarantined'::text,v_existing.id,v_existing.workspace_id;
end;
$function$;

revoke all on function private.receive_affiliate_webhook_event(text,text,text,text,text,timestamptz) from public,anon,authenticated;
-- Grant only to service_role in the isolated deployment migration after confirming
-- the Supabase role exists and reviewing the deployed Edge Function trust boundary.
-- Do not grant to authenticated/anon or call this RPC from the browser.

alter table public.affiliate_webhook_inbox enable row level security;
alter table public.affiliate_webhook_inbox force row level security;
alter table public.affiliate_webhook_conflicts enable row level security;
alter table public.affiliate_webhook_conflicts force row level security;
-- No browser policies or grants: default deny. Operator reporting should use a
-- separately reviewed, redacted view/RPC after tenant rollout.

     or p_event_type is null or length(btrim(p_event_type)) not between 1 and 80
     or p_click_ref is null or length(btrim(p_click_ref)) not between 1 and 200 then
    raise exception 'affiliate_webhook_payload_invalid';
  end if;

  select c.workspace_id,c.id into v_workspace_id,v_click_id
  from public.affiliate_clicks c
  where c.click_ref=p_click_ref
  order by c.created_at desc
  limit 2;

  if not found or v_workspace_id is null then
    return query select 'unmatched_click'::text,null::uuid,null::uuid;
    return;
  end if;

  -- A click_ref must resolve uniquely; ambiguous legacy references fail closed.
  if (select count(*) from public.affiliate_clicks c where c.click_ref=p_click_ref) <> 1 then
    return query select 'ambiguous_click'::text,null::uuid,null::uuid;
    return;
  end if;

  insert into public.affiliate_webhook_inbox(
    workspace_id,click_id,provider_key,external_event_id,body_sha256,event_type,provider_occurred_at
  ) values (
    v_workspace_id,v_click_id,p_provider_key,p_external_event_id,p_body_sha256,p_event_type,p_provider_occurred_at
  )
  on conflict(provider_key,external_event_id) do nothing
  returning id into v_new_id;

  if v_new_id is not null then
    return query select 'accepted'::text,v_new_id,v_workspace_id;
    return;
  end if;

  select i.* into v_existing
  from public.affiliate_webhook_inbox i
  where i.provider_key=p_provider_key and i.external_event_id=p_external_event_id
  for update;

  if v_existing.body_sha256=p_body_sha256
     and v_existing.workspace_id=v_workspace_id
     and v_existing.click_id=v_click_id then
    return query select 'duplicate'::text,v_existing.id,v_existing.workspace_id;
    return;
  end if;

  insert into public.affiliate_webhook_conflicts(
    provider_key,external_event_id,accepted_body_sha256,conflicting_body_sha256
  ) values (
    p_provider_key,p_external_event_id,v_existing.body_sha256,p_body_sha256
  ) on conflict do nothing;

  if v_existing.state in ('received','processing') then
    update public.affiliate_webhook_inbox
    set state='quarantined',failure_code='event_identity_payload_conflict'
    where id=v_existing.id;
  end if;

  return query select 'conflict_quarantined'::text,v_existing.id,v_existing.workspace_id;
end;
$function$;

revoke all on function private.receive_affiliate_webhook_event(text,text,text,text,text,timestamptz) from public,anon,authenticated;
-- Grant only to service_role in the isolated deployment migration after confirming
-- the Supabase role exists and reviewing the deployed Edge Function trust boundary.
-- Do not grant to authenticated/anon or call this RPC from the browser.

alter table public.affiliate_webhook_inbox enable row level security;
alter table public.affiliate_webhook_inbox force row level security;
alter table public.affiliate_webhook_conflicts enable row level security;
alter table public.affiliate_webhook_conflicts force row level security;
-- No browser policies or grants: default deny. Operator reporting should use a
-- separately reviewed, redacted view/RPC after tenant rollout.

     or p_external_event_id is null or length(btrim(p_external_event_id)) not between 1 and 200
     or p_body_sha256 !~ '^[a-f0-9]{64}$'
     or p_event_type is null or length(btrim(p_event_type)) not between 1 and 80
     or p_click_ref is null or length(btrim(p_click_ref)) not between 1 and 200 then
    raise exception 'affiliate_webhook_payload_invalid';
  end if;

  select c.workspace_id,c.id into v_workspace_id,v_click_id
  from public.affiliate_clicks c
  where c.click_ref=p_click_ref
  order by c.created_at desc
  limit 2;

  if not found or v_workspace_id is null then
    return query select 'unmatched_click'::text,null::uuid,null::uuid;
    return;
  end if;

  -- A click_ref must resolve uniquely; ambiguous legacy references fail closed.
  if (select count(*) from public.affiliate_clicks c where c.click_ref=p_click_ref) <> 1 then
    return query select 'ambiguous_click'::text,null::uuid,null::uuid;
    return;
  end if;

  insert into public.affiliate_webhook_inbox(
    workspace_id,click_id,provider_key,external_event_id,body_sha256,event_type,provider_occurred_at
  ) values (
    v_workspace_id,v_click_id,p_provider_key,p_external_event_id,p_body_sha256,p_event_type,p_provider_occurred_at
  )
  on conflict(provider_key,external_event_id) do nothing
  returning id into v_new_id;

  if v_new_id is not null then
    return query select 'accepted'::text,v_new_id,v_workspace_id;
    return;
  end if;

  select i.* into v_existing
  from public.affiliate_webhook_inbox i
  where i.provider_key=p_provider_key and i.external_event_id=p_external_event_id
  for update;

  if v_existing.body_sha256=p_body_sha256
     and v_existing.workspace_id=v_workspace_id
     and v_existing.click_id=v_click_id then
    return query select 'duplicate'::text,v_existing.id,v_existing.workspace_id;
    return;
  end if;

  insert into public.affiliate_webhook_conflicts(
    provider_key,external_event_id,accepted_body_sha256,conflicting_body_sha256
  ) values (
    p_provider_key,p_external_event_id,v_existing.body_sha256,p_body_sha256
  ) on conflict do nothing;

  if v_existing.state in ('received','processing') then
    update public.affiliate_webhook_inbox
    set state='quarantined',failure_code='event_identity_payload_conflict'
    where id=v_existing.id;
  end if;

  return query select 'conflict_quarantined'::text,v_existing.id,v_existing.workspace_id;
end;
$function$;

revoke all on function private.receive_affiliate_webhook_event(text,text,text,text,text,timestamptz) from public,anon,authenticated;
-- Grant only to service_role in the isolated deployment migration after confirming
-- the Supabase role exists and reviewing the deployed Edge Function trust boundary.
-- Do not grant to authenticated/anon or call this RPC from the browser.

alter table public.affiliate_webhook_inbox enable row level security;
alter table public.affiliate_webhook_inbox force row level security;
alter table public.affiliate_webhook_conflicts enable row level security;
alter table public.affiliate_webhook_conflicts force row level security;
-- No browser policies or grants: default deny. Operator reporting should use a
-- separately reviewed, redacted view/RPC after tenant rollout.
