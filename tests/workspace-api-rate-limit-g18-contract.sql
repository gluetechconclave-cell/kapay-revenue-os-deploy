-- G18 contract fragment; included from the G15 disposable PostgreSQL harness.
-- Uses only the harness' synthetic Auth users and workspace fixture.

do $assert$
begin
  if not has_function_privilege('authenticated','public.consume_workspace_api_rate_limit(text,uuid)','EXECUTE') then
    raise exception 'FAIL: authenticated lacks rate-limit RPC';
  end if;
  if has_function_privilege('anon','public.consume_workspace_api_rate_limit(text,uuid)','EXECUTE') then
    raise exception 'FAIL: anon can execute rate-limit RPC';
  end if;
  if has_table_privilege('authenticated','private.workspace_api_rate_limits','SELECT') then
    raise exception 'FAIL: authenticated can read private rate-limit buckets';
  end if;
end
$assert$;

reset role;
insert into private.workspace_memberships(workspace_id,user_id,role,status,invited_by)
select w.id,'33333333-3333-4333-8333-333333333333','admin','active',w.owner_user_id
from public.workspaces w
where w.owner_user_id='11111111-1111-4111-8111-111111111111'
on conflict (workspace_id,user_id) do update set role='admin',status='active';

set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $assert$
declare v_workspace uuid; i integer;
begin
  select id into v_workspace from public.workspaces
  where owner_user_id='11111111-1111-4111-8111-111111111111';
  for i in 1..5 loop
    if not public.consume_workspace_api_rate_limit('invite',v_workspace) then
      raise exception 'FAIL: invite quota blocked before five requests';
    end if;
  end loop;
  if public.consume_workspace_api_rate_limit('invite',v_workspace) then
    raise exception 'FAIL: sixth invite request exceeded quota without blocking';
  end if;
  if not public.consume_workspace_api_rate_limit('list',v_workspace) then
    raise exception 'FAIL: list action incorrectly shares invite quota';
  end if;
end
$assert$;
reset role;

-- A second active administrator shares the same workspace quota.
set local role authenticated;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
do $assert$
declare v_workspace uuid;
begin
  select id into v_workspace from public.workspaces
  where owner_user_id='11111111-1111-4111-8111-111111111111';
  if public.consume_workspace_api_rate_limit('invite',v_workspace) then
    raise exception 'FAIL: workspace invite quota was not shared across administrators';
  end if;
  if not public.consume_workspace_api_rate_limit('list',v_workspace) then
    raise exception 'FAIL: user invite quota leaked into another action';
  end if;
end
$assert$;
reset role;

-- A non-member cannot poison a workspace bucket by supplying its UUID.
reset role;
select set_config('test.workspace_id',(
  select id::text from public.workspaces
  where owner_user_id='11111111-1111-4111-8111-111111111111'
),true);
set local role authenticated;
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',true);
do $assert$
declare v_workspace uuid := current_setting('test.workspace_id')::uuid;
begin
  if public.consume_workspace_api_rate_limit('revoke',v_workspace) then
    raise exception 'FAIL: non-member consumed workspace quota';
  end if;
end
$assert$;
reset role;
do $assert$
declare v_workspace uuid;
begin
  select id into v_workspace from public.workspaces
  where owner_user_id='11111111-1111-4111-8111-111111111111';
  if exists (
    select 1 from private.workspace_api_rate_limits
    where action='revoke' and scope_type='workspace' and scope_id=v_workspace::text
  ) then
    raise exception 'FAIL: unauthorized caller created a workspace bucket';
  end if;
end
$assert$;

-- Missing identity and unknown action fail closed.
set local role authenticated;
select set_config('request.jwt.claim.sub','',true);
do $assert$
begin
  if public.consume_workspace_api_rate_limit('list',null) then
    raise exception 'FAIL: anonymous identity passed rate limiter';
  end if;
  if public.consume_workspace_api_rate_limit('unknown',null) then
    raise exception 'FAIL: unknown action passed rate limiter';
  end if;
end
$assert$;
reset role;

-- Expired fixed windows reset atomically instead of permanently blocking the user.
update private.workspace_api_rate_limits
set window_started_at=now()-interval '2 hours'
where action='invite';
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $assert$
declare v_workspace uuid;
begin
  select id into v_workspace from public.workspaces
  where owner_user_id='11111111-1111-4111-8111-111111111111';
  if not public.consume_workspace_api_rate_limit('invite',v_workspace) then
    raise exception 'FAIL: expired invite quota did not reset';
  end if;
end
$assert$;
reset role;
