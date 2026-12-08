#!/usr/bin/env bash
set -euo pipefail
: "${PGHOST:?PGHOST is required}"
: "${PGUSER:?PGUSER is required}"
: "${PGDATABASE:?PGDATABASE is required}"
a="$(mktemp)"; b="$(mktemp)"; trap 'rm -f "$a" "$b"' EXIT
psql -v ON_ERROR_STOP=1 <<'SQL'
drop schema if exists finance_g42_race cascade;
create schema finance_g42_race;
create table finance_g42_race.terms(id integer primary key,status text not null,approved_by text);
insert into finance_g42_race.terms values(1,'draft',null);
create function finance_g42_race.approve(p_actor text,p_hold boolean)
returns text language plpgsql as $$
declare v_status text;
begin
 select status into v_status from finance_g42_race.terms where id=1 for update;
 if v_status='approved' then return 'already_approved'; end if;
 if p_hold then perform pg_sleep(1); end if;
 update finance_g42_race.terms set status='approved',approved_by=p_actor where id=1 and status='draft';
 return 'approved';
end $$;
SQL
psql -v ON_ERROR_STOP=1 -Atqc "select finance_g42_race.approve('reviewer-A',true)" >"$a" 2>&1 & p1=$!
sleep 0.15
psql -v ON_ERROR_STOP=1 -Atqc "select finance_g42_race.approve('reviewer-B',false)" >"$b" 2>&1 & p2=$!
wait "$p1"; wait "$p2"
x="$(cat "$a")"; y="$(cat "$b")"
if ! { [[ "$x" == approved && "$y" == already_approved ]] || [[ "$y" == approved && "$x" == already_approved ]]; }; then
 echo "G42 approval race failed: '$x' / '$y'"; exit 1
fi
count="$(psql -v ON_ERROR_STOP=1 -Atqc "select count(*) from finance_g42_race.terms where status='approved'")"
[[ "$count" == 1 ]] || { echo "G42 duplicate approval detected"; exit 1; }
psql -v ON_ERROR_STOP=1 -c "drop schema finance_g42_race cascade" >/dev/null
echo "G42 two-session approval race: PASS"
