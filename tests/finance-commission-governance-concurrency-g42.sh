#!/usr/bin/env bash
set -euo pipefail
: "${PGHOST:?PGHOST is required}"
: "${PGUSER:?PGUSER is required}"
: "${PGDATABASE:?PGDATABASE is required}"
a="$(mktemp)"; b="$(mktemp)"; trap 'rm -f "$a" "$b"' EXIT

# Reproduce the G42 SECURITY INVOKER RPC, trusted membership helper, forced RLS,
# authenticated actor identity and immutable approval trigger in disposable PostgreSQL.
psql -v ON_ERROR_STOP=1 <<'SQL'
drop schema if exists finance_g42_race cascade;
create schema finance_g42_race;
create schema if not exists auth;
do $fn$ begin
 if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end $fn$;
create or replace function auth.uid() returns uuid language sql stable set search_path=''
as $fn$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $fn$;
grant usage on schema auth,finance_g42_race to authenticated;
grant execute on function auth.uid() to authenticated;
create table finance_g42_race.memberships(workspace_id uuid not null,user_id uuid not null,role text not null,status text not null default 'active',primary key(workspace_id,user_id));
create function finance_g42_race.has_approver_role(p_workspace uuid) returns boolean
language sql stable security definer set search_path=''
as $fn$ select exists(select 1 from finance_g42_race.memberships m where m.workspace_id=p_workspace and m.user_id=auth.uid() and m.status='active' and m.role in('owner','admin')) $fn$;
revoke all on finance_g42_race.memberships from public,authenticated;
revoke all on function finance_g42_race.has_approver_role(uuid) from public;
grant execute on function finance_g42_race.has_approver_role(uuid) to authenticated;
create table finance_g42_race.terms(
 id integer primary key,workspace_id uuid not null,status text not null,created_by uuid not null,
 approved_by uuid,approved_at timestamptz,effective_from timestamptz not null,evidence_digest text
);
alter table finance_g42_race.terms enable row level security;
alter table finance_g42_race.terms force row level security;
create policy terms_read on finance_g42_race.terms for select to authenticated
 using(finance_g42_race.has_approver_role(workspace_id));
create policy terms_approve on finance_g42_race.terms for update to authenticated
 using(finance_g42_race.has_approver_role(workspace_id))
 with check(finance_g42_race.has_approver_role(workspace_id));
create function finance_g42_race.guard_approval() returns trigger language plpgsql set search_path=''
as $fn$ begin
 if old.status='approved' then raise exception 'approved_terms_immutable' using errcode='23514'; end if;
 if new.status='approved' and (
   new.approved_by is distinct from auth.uid() or new.approved_by=new.created_by or
   new.approved_at is null or new.effective_from<new.approved_at or
   new.evidence_digest is null or length(new.evidence_digest)<>64 or new.evidence_digest ~ '[^0-9a-f]'
 ) then raise exception 'trusted_independent_nonretroactive_approval_required' using errcode='23514'; end if;
 -- Test-only delay widens the race window while the row lock is held.
 if new.status='approved' and auth.uid()='22222222-2222-4222-8222-222222222222'::uuid then perform pg_sleep(1); end if;
 return new;
end $fn$;
create trigger terms_guard before update on finance_g42_race.terms for each row execute function finance_g42_race.guard_approval();
create function finance_g42_race.approve(p_terms_id integer,p_evidence_digest text) returns text
language plpgsql security invoker set search_path=''
as $fn$ declare n integer; begin
 update finance_g42_race.terms
 set status='approved',approved_by=auth.uid(),approved_at=clock_timestamp(),evidence_digest=p_evidence_digest
 where id=p_terms_id and status='draft';
 get diagnostics n=row_count;
 if n=1 then return 'approved'; end if;
 if exists(select 1 from finance_g42_race.terms where id=p_terms_id and status='approved') then return 'already_approved'; end if;
 return 'not_found_or_forbidden';
end $fn$;
revoke all on function finance_g42_race.approve(integer,text) from public;
grant execute on function finance_g42_race.approve(integer,text) to authenticated;
grant select,update on finance_g42_race.terms to authenticated;
insert into finance_g42_race.memberships values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','22222222-2222-4222-8222-222222222222','owner','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','admin','active');
insert into finance_g42_race.terms(id,workspace_id,status,created_by,effective_from)
values(1,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','draft','11111111-1111-4111-8111-111111111111',clock_timestamp()+interval '1 day');
SQL

psql -v ON_ERROR_STOP=1 -Atqc "set role authenticated; select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false); select finance_g42_race.approve(1,repeat('a',64))" >"$a" 2>&1 & p1=$!
sleep 0.15
psql -v ON_ERROR_STOP=1 -Atqc "set role authenticated; select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',false); select finance_g42_race.approve(1,repeat('b',64))" >"$b" 2>&1 & p2=$!
wait "$p1"; wait "$p2"
x="$(tail -n1 "$a")"; y="$(tail -n1 "$b")"
if ! { [[ "$x" == approved && "$y" == already_approved ]] || [[ "$y" == approved && "$x" == already_approved ]]; }; then
 echo "G42 trusted approval race failed: '$x' / '$y'"; exit 1
fi
count="$(psql -v ON_ERROR_STOP=1 -Atqc "select count(*) from finance_g42_race.terms where status='approved'")"
actor="$(psql -v ON_ERROR_STOP=1 -Atqc "select approved_by from finance_g42_race.terms where id=1")"
[[ "$count" == 1 ]] || { echo "G42 duplicate approval detected"; exit 1; }
[[ "$actor" == "22222222-2222-4222-8222-222222222222" ]] || [[ "$actor" == "33333333-3333-4333-8333-333333333333" ]] || { echo "G42 actor provenance invalid"; exit 1; }
psql -v ON_ERROR_STOP=1 -c "drop schema finance_g42_race cascade" >/dev/null
echo "G42 two-session trusted maker-checker approval race with forced RLS: PASS"
