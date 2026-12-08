#!/usr/bin/env bash
set -euo pipefail

# G34 two-session idempotent commission delta posting; disposable PostgreSQL only.
psql -v ON_ERROR_STOP=1 <<'SQL'
drop schema if exists finance_g34_race cascade;
create schema finance_g34_race;
create table finance_g34_race.snapshots(
 id integer primary key,commission numeric(20,4),sale numeric(20,4),currency char(3),policy text
);
create table finance_g34_race.gross_adjustments(
 snapshot_id integer,amount numeric(20,4),currency char(3)
);
create table finance_g34_race.ledger(
 id bigint generated always as identity primary key,snapshot_id integer,calc_key text unique,
 delta numeric(20,4),currency char(3)
);
insert into finance_g34_race.snapshots values(1,10,100,'USD','pro_rata');
insert into finance_g34_race.gross_adjustments values(1,40,'USD');
create function finance_g34_race.post(p_snapshot integer,p_key text,p_hold boolean default false)
returns text language plpgsql as $$
declare s finance_g34_race.snapshots%rowtype; gross numeric(20,4); current_total numeric(20,4); target numeric(20,4); delta numeric(20,4);
begin
 select * into s from finance_g34_race.snapshots where id=p_snapshot for update;
 if exists(select 1 from finance_g34_race.ledger where calc_key=p_key) then return 'duplicate'; end if;
 if p_hold then perform pg_sleep(1); end if;
 select coalesce(sum(amount),0) into gross from finance_g34_race.gross_adjustments where snapshot_id=p_snapshot;
 target:=round(s.commission*least(1,gross/s.sale),2);
 select coalesce(sum(l.delta),0) into current_total from finance_g34_race.ledger l where l.snapshot_id=p_snapshot;
 delta:=target-current_total;
 if delta=0 then return 'no_change'; end if;
 insert into finance_g34_race.ledger(snapshot_id,calc_key,delta,currency) values(p_snapshot,p_key,delta,s.currency);
 return 'posted';
end $$;
SQL
psql -v ON_ERROR_STOP=1 -Atqc "select finance_g34_race.post(1,'same-calc',true)" >/tmp/g34-post-a.log 2>&1 &
a=$!
sleep 0.15
psql -v ON_ERROR_STOP=1 -Atqc "select finance_g34_race.post(1,'same-calc',false)" >/tmp/g34-post-b.log 2>&1 &
b=$!
wait "$a"; wait "$b"
one="$(cat /tmp/g34-post-a.log)"
two="$(cat /tmp/g34-post-b.log)"
if [[ "$one" != "posted" || "$two" != "duplicate" ]]; then
 echo "G34 failure: concurrent same calculation expected posted/duplicate, got '$one'/'$two'"
 exit 1
fi
rows="$(psql -v ON_ERROR_STOP=1 -Atqc "select count(*) from finance_g34_race.ledger where calc_key='same-calc'")"
amount="$(psql -v ON_ERROR_STOP=1 -Atqc "select sum(delta) from finance_g34_race.ledger where snapshot_id=1")"
[[ "$rows" == "1" && "$amount" == "4.0000" ]] || { echo "G34 failure: duplicate commission recovery posted"; exit 1; }
psql -v ON_ERROR_STOP=1 -c "drop schema finance_g34_race cascade" >/dev/null
echo "G34 concurrent commission delta idempotency contract passed."
