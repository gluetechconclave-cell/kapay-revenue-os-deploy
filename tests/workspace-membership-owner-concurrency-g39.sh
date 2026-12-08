#!/usr/bin/env bash
set -euo pipefail

: "${PGHOST:?PGHOST is required}"
: "${PGUSER:?PGUSER is required}"
: "${PGDATABASE:?PGDATABASE is required}"

log_a="$(mktemp)"
log_b="$(mktemp)"
trap 'rm -f "$log_a" "$log_b"' EXIT

psql -v ON_ERROR_STOP=1 <<'SQL'
do $roles$ begin
 create role authenticated nologin;
exception when duplicate_object then null;
end $roles$;
do $roles$ begin
 create role anon nologin;
exception when duplicate_object then null;
end $roles$;
create schema if not exists auth;
create schema if not exists private;
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

create table auth.users (
  id uuid primary key,
  email text,
  email_confirmed_at timestamptz,
  raw_user_meta_data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create or replace function auth.uid()
returns uuid language sql stable set search_path=''
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade
);
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path=''
as $$ begin insert into public.profiles values(new.id) on conflict do nothing; return new; end $$;
create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();

create table public.directions (
  id uuid primary key,
  code text not null unique,
  name text not null
);
SQL

psql -v ON_ERROR_STOP=1 -f docs/sql/WORKSPACE-IDENTITY-CORE-DRAFT.sql
psql -v ON_ERROR_STOP=1 -f docs/sql/WORKSPACE-MEMBERSHIP-LIFECYCLE-G15-DRAFT.sql

psql -v ON_ERROR_STOP=1 <<'SQL'
insert into auth.users(id,email,email_confirmed_at) values
('11111111-1111-4111-8111-111111111111','owner-a@example.test',now()),
('22222222-2222-4222-8222-222222222222','owner-b@example.test',now());

insert into private.workspace_memberships(workspace_id,user_id,role,status)
select w.id,'22222222-2222-4222-8222-222222222222','owner','active'
from public.workspaces w
where w.owner_user_id='11111111-1111-4111-8111-111111111111'
  and w.kind='personal';
SQL

workspace_id="$(psql -v ON_ERROR_STOP=1 -Atqc "select id from public.workspaces where owner_user_id='11111111-1111-4111-8111-111111111111' and kind='personal'")"
test -n "$workspace_id"

# Session A demotes owner A, then deliberately holds the transaction-level
# workspace lock. Session B races to demote the other owner on a separate row.
(
  psql -v ON_ERROR_STOP=1 >"$log_a" 2>&1 <<SQL
begin;
update private.workspace_memberships
set status='suspended',updated_at=now()
where workspace_id='$workspace_id'
  and user_id='11111111-1111-4111-8111-111111111111';
select pg_sleep(2);
commit;
SQL
) &
pid_a=$!

sleep 0.25
set +e
psql -v ON_ERROR_STOP=1 >"$log_b" 2>&1 <<SQL
update private.workspace_memberships
set status='suspended',updated_at=now()
where workspace_id='$workspace_id'
  and user_id='22222222-2222-4222-8222-222222222222';
SQL
status_b=$?
set -e

wait "$pid_a"

if [ "$status_b" -eq 0 ]; then
  echo "FAIL: concurrent transactions removed both active workspace owners" >&2
  cat "$log_a" "$log_b" >&2
  exit 1
fi
if ! grep -q "workspace_requires_an_active_owner" "$log_b"; then
  echo "FAIL: second owner transition failed for an unexpected reason" >&2
  cat "$log_a" "$log_b" >&2
  exit 1
fi

active_owners="$(psql -v ON_ERROR_STOP=1 -Atqc "select count(*) from private.workspace_memberships where workspace_id='$workspace_id' and role='owner' and status='active'")"
if [ "$active_owners" != "1" ]; then
  echo "FAIL: expected exactly one active owner after race, got $active_owners" >&2
  cat "$log_a" "$log_b" >&2
  exit 1
fi

# The remaining owner must also be protected from a subsequent solo demotion.
set +e
psql -v ON_ERROR_STOP=1 -c "update private.workspace_memberships set role='manager' where workspace_id='$workspace_id' and user_id='22222222-2222-4222-8222-222222222222'" >"$log_b" 2>&1
solo_status=$?
set -e
if [ "$solo_status" -eq 0 ] || ! grep -q "workspace_requires_an_active_owner" "$log_b"; then
  echo "FAIL: final active owner could be demoted" >&2
  cat "$log_b" >&2
  exit 1
fi

echo "G39 two-session final-owner concurrency contract: PASS"
