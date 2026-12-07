-- Disposable PostgreSQL contract for G6 queue claims, lease recovery and stale-worker fencing.
-- No Production schema or data. Transaction is rolled back.
begin;
create schema webhook_processor_contract;
create table webhook_processor_contract.inbox(
 id uuid primary key,
 state text not null check(state in ('received','processing','retry_wait','processed','rejected','quarantined')),
 attempt_count integer not null default 0,
 available_at timestamptz not null default now(),
 lease_owner text,
 lease_token uuid,
 lease_until timestamptz,
 last_attempt_at timestamptz,
 failure_code text
);
create function webhook_processor_contract.claim(p_worker text,p_limit int,p_lease_seconds int,p_max int)
returns table(id uuid,token uuid,attempts int)
language plpgsql as $$
begin
 update webhook_processor_contract.inbox i
 set state='quarantined',failure_code='processing_attempt_limit_exceeded',
     lease_owner=null,lease_token=null,lease_until=null
 where i.attempt_count>=p_max
   and ((i.state in ('received','retry_wait') and i.available_at<=now())
     or (i.state='processing' and i.lease_until<=now()));
 return query
 with candidates as (
   select i.id from webhook_processor_contract.inbox i
   where i.attempt_count<p_max
    and ((i.state in ('received','retry_wait') and i.available_at<=now())
      or (i.state='processing' and i.lease_until<=now()))
   order by i.available_at,i.id for update skip locked limit p_limit
 ), claimed as (
   update webhook_processor_contract.inbox i
   set state='processing',attempt_count=i.attempt_count+1,
       last_attempt_at=now(),lease_owner=p_worker,lease_token=gen_random_uuid(),
       lease_until=now()+make_interval(secs=>p_lease_seconds)
   from candidates c where i.id=c.id returning i.id,i.lease_token,i.attempt_count
 )
 select * from claimed;
end $$;
create function webhook_processor_contract.retry(p_id uuid,p_token uuid,p_code text,p_delay int,p_max int)
returns boolean language plpgsql as $$
declare n int;
begin
 update webhook_processor_contract.inbox
 set state=case when attempt_count>=p_max then 'quarantined' else 'retry_wait' end,
     available_at=now()+make_interval(secs=>p_delay),failure_code=p_code,
     lease_owner=null,lease_token=null,lease_until=null
 where id=p_id and state='processing' and lease_token=p_token;
 get diagnostics n=row_count;
 return n=1;
end $$;

insert into webhook_processor_contract.inbox(id,state) values
 ('00000000-0000-4000-8000-000000000001','received'),
 ('00000000-0000-4000-8000-000000000002','processing'),
 ('00000000-0000-4000-8000-000000000003','retry_wait');
update webhook_processor_contract.inbox set attempt_count=1, lease_owner='dead-worker',
 lease_token='10000000-0000-4000-8000-000000000001',
 lease_until=now()+interval '1 hour' where id='00000000-0000-4000-8000-000000000002';
update webhook_processor_contract.inbox set available_at=now()+interval '1 hour'
 where id='00000000-0000-4000-8000-000000000003';

do $$
declare a record; old_token uuid;
begin
 select * into a from webhook_processor_contract.claim('worker-A',1,60,3);
 if a.id is null or a.attempts<>1 then raise exception 'first delivery not claimed'; end if;
 old_token:=a.token;

 if webhook_processor_contract.retry(a.id,gen_random_uuid(),'temporary_failure',30,3) then
   raise exception 'stale token unexpectedly rescheduled event';
 end if;
 if not webhook_processor_contract.retry(a.id,old_token,'temporary_failure',0+5,3) then
   raise exception 'current lease token failed to schedule retry';
 end if;
 if exists(select 1 from webhook_processor_contract.claim('worker-B',1,60,3)) then
   raise exception 'retry was claimed before available_at';
 end if;
 update webhook_processor_contract.inbox set available_at=now()-interval '1 second'
 where id=a.id;
 select * into a from webhook_processor_contract.claim('worker-B',1,60,3);
 if a.id is null or a.attempts<>2 or a.token=old_token then
   raise exception 'retry claim did not rotate lease token';
 end if;

 -- Expired lease from a crashed worker can be reclaimed, with a new fencing token.
 update webhook_processor_contract.inbox set lease_until=now()-interval '1 minute'
 where id='00000000-0000-4000-8000-000000000002';
 select * into a from webhook_processor_contract.claim('recovery-worker',1,60,3);
 if a.id is null or a.attempts<>2
    or a.token='10000000-0000-4000-8000-000000000001' then
   raise exception 'expired lease was not recovered with a fresh fencing token';
 end if;

 -- A worker that exhausted the attempt budget is quarantined, not retried forever.
 update webhook_processor_contract.inbox set attempt_count=3,lease_until=now()-interval '1 second'
 where id='00000000-0000-4000-8000-000000000002';
 perform * from webhook_processor_contract.claim('worker-C',1,60,3);
 if (select state from webhook_processor_contract.inbox where id='00000000-0000-4000-8000-000000000002')<>'quarantined' then
   raise exception 'attempt limit did not quarantine expired work';
 end if;
end $$;
rollback;
