-- G18 durable authenticated API rate limits — REVIEW DRAFT ONLY.
-- Depends on the workspace identity core (private schema + auth.uid()).
-- No deployment or live database changes are performed by this file.

create table if not exists private.workspace_api_rate_limits (
  action text not null check (action in ('invite','accept','list','list_invitations','revoke','member_update')),
  scope_type text not null check (scope_type in ('user','workspace')),
  scope_id text not null,
  window_started_at timestamptz not null,
  request_count integer not null check (request_count > 0),
  updated_at timestamptz not null default now(),
  primary key (action, scope_type, scope_id),
  constraint workspace_api_rate_scope_shape check (
    ((scope_type='user' or scope_type='workspace') and scope_id ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
  )
);

create index if not exists workspace_api_rate_limits_updated_idx
  on private.workspace_api_rate_limits(updated_at);

alter table private.workspace_api_rate_limits enable row level security;
revoke all on private.workspace_api_rate_limits from public, anon, authenticated;

create or replace function public.consume_workspace_api_rate_limit(
  p_action text,
  p_workspace_id uuid default null
)
returns boolean
language plpgsql
volatile
security definer
set search_path = ''
as $function$
declare
  v_actor uuid := (select auth.uid());
  v_window interval;
  v_limit integer;
  v_count integer;
begin
  if v_actor is null then
    return false;
  end if;

  case p_action
    when 'invite' then v_window := interval '1 hour'; v_limit := 5;
    when 'accept' then v_window := interval '1 minute'; v_limit := 10;
    when 'list' then v_window := interval '1 minute'; v_limit := 60;
    when 'list_invitations' then v_window := interval '1 minute'; v_limit := 60;
    when 'revoke' then v_window := interval '1 minute'; v_limit := 20;
    when 'member_update' then v_window := interval '1 minute'; v_limit := 20;
    else return false;
  end case;

  if (p_action='accept' and p_workspace_id is not null)
     or (p_action<>'accept' and p_workspace_id is null) then
    return false;
  end if;

  if p_workspace_id is not null and not private.can_manage_workspace(p_workspace_id) then
    return false;
  end if;

  -- Bounded retention; no paid scheduler or separate maintenance endpoint is required.
  delete from private.workspace_api_rate_limits
  where updated_at < now() - interval '7 days';

  -- User bucket: cannot be bypassed by switching workspace IDs.
  insert into private.workspace_api_rate_limits(
    action,scope_type,scope_id,window_started_at,request_count,updated_at
  ) values (
    p_action,'user',v_actor::text,now(),1,now()
  )
  on conflict (action,scope_type,scope_id) do update
    set window_started_at = case
          when private.workspace_api_rate_limits.window_started_at <= now()-v_window then now()
          else private.workspace_api_rate_limits.window_started_at end,
        request_count = case
          when private.workspace_api_rate_limits.window_started_at <= now()-v_window then 1
          else private.workspace_api_rate_limits.request_count+1 end,
        updated_at=now()
  returning request_count into v_count;

  if v_count > v_limit then
    return false;
  end if;

  -- Workspace bucket: one atomic shared row serializes concurrent members.
  if p_workspace_id is not null then
    insert into private.workspace_api_rate_limits(
      action,scope_type,scope_id,window_started_at,request_count,updated_at
    ) values (
      p_action,'workspace',p_workspace_id::text,now(),1,now()
    )
    on conflict (action,scope_type,scope_id) do update
      set window_started_at = case
            when private.workspace_api_rate_limits.window_started_at <= now()-v_window then now()
            else private.workspace_api_rate_limits.window_started_at end,
          request_count = case
            when private.workspace_api_rate_limits.window_started_at <= now()-v_window then 1
            else private.workspace_api_rate_limits.request_count+1 end,
          updated_at=now()
    returning request_count into v_count;

    if v_count > v_limit then
      return false;
    end if;

  end if;

  return true;
end;
$function$;

revoke all on function public.consume_workspace_api_rate_limit(text,uuid) from public, anon;
grant execute on function public.consume_workspace_api_rate_limit(text,uuid) to authenticated;

comment on function public.consume_workspace_api_rate_limit(text,uuid) is
  'Atomic fixed-window user and workspace API rate limit. Returns false when over quota; no IP or bearer token is stored.';
