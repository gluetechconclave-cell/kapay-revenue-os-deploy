#!/usr/bin/env bash
set -euo pipefail

# G33 disposable PostgreSQL concurrency test. Never points at Supabase.
psql -v ON_ERROR_STOP=1 <<'SQL'
drop schema if exists finance_g33_race cascade;
create schema finance_g33_race;
create table finance_g33_race.conversions(id integer primary key,gross_amount numeric(20,4),currency char(3));
create table finance_g33_race.adjustments(id integer primary key,conversion_id integer,amount numeric(20,4),currency char(3),state text default 'pending');
create table finance_g33_race.ledger(adjustment_id integer primary key,conversion_id integer,amount numeric(20,4),currency char(3));
insert into finance_g33_race.conversions values(1,100,'USD');
insert into finance_g33_race.adjustments(id,conversion_id,amount,currency) values(1,1,70,'USD'),(2,1,70,'USD');
create function finance_g33_race.approve(p_adjustment integer,p_hold boolean default false) returns text language plpgsql as $$
declare a finance_g33_race.adjustments%rowtype; c finance_g33_race.conversions%rowtype; used numeric(20,4);
begin
 select * into a from finance_g33_race.adjustments where id=p_adjustment;
 select * into c from finance_g33_race.conversions where id=a.conversion_id for update;
 if a.state<>'pending' then return 'already_decided'; end if;
 if p_hold then perform pg_sleep(1); end if;
 select coalesce(sum(amount),0) into used from finance_g33_race.ledger where conversion_id=c.id;
 if used+a.amount>c.gross_amount then
  update finance_g33_race.adjustments set state='rejected' where id=a.id;
  return 'limit_rejected';
 end if;
 insert into finance_g33_race.ledger values(a.id,c.id,a.amount,a.currency);
 update finance_g33_race.adjustments set state='approved' where id=a.id;
 return 'approved';
end $$;
SQL
psql -v ON_ERROR_STOP=1 -Atqc "select finance_g33_race.approve(1,true)" >/tmp/g33-approve-a.log 2>&1 &
a=$!
sleep 0.15
psql -v ON_ERROR_STOP=1 -Atqc "select finance_g33_race.approve(2,false)" >/tmp/g33-approve-b.log 2>&1 &
b=$!
wait "$a"; wait "$b"
one="$(cat /tmp/g33-approve-a.log)"
two="$(cat /tmp/g33-approve-b.log)"
if [[ "$one" != "approved" || "$two" != "limit_rejected" ]]; then
 echo "G33 failure: concurrent approvals expected approved/limit_rejected, got '$one'/'$two'"
 exit 1
fi
net="$(psql -v ON_ERROR_STOP=1 -Atqc "select coalesce(sum(amount),0) from finance_g33_race.ledger")"
[[ "$net" == "70.0000" || "$net" == "70" ]] || { echo "G33 failure: approved gross adjustments exceed cap: $net"; exit 1; }
states="$(psql -v ON_ERROR_STOP=1 -Atqc "select string_agg(state,',' order by id) from finance_g33_race.adjustments")"
[[ "$states" == "approved,rejected" ]] || { echo "G33 failure: unexpected decision states '$states'"; exit 1; }
psql -v ON_ERROR_STOP=1 -c "drop schema finance_g33_race cascade" >/dev/null
echo "G33 concurrent refund/chargeback cap contract passed."
