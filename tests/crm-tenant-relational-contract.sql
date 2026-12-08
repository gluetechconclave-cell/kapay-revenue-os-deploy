-- Isolated test of the exact CRM edge set in the additive migration draft.
-- PostgreSQL 17 ephemeral CI database only.
\set ON_ERROR_STOP on
begin;

create table workspaces(id uuid primary key);
create table accounts(id uuid primary key, workspace_id uuid not null references workspaces(id), unique(workspace_id,id));
create table contacts(id uuid primary key, workspace_id uuid not null references workspaces(id), account_id uuid, unique(workspace_id,id),
  foreign key(workspace_id,account_id) references accounts(workspace_id,id));
create table leads(id uuid primary key, workspace_id uuid not null references workspaces(id), account_id uuid, contact_id uuid,
  foreign key(workspace_id,account_id) references accounts(workspace_id,id),
  foreign key(workspace_id,contact_id) references contacts(workspace_id,id));
create table opportunities(id uuid primary key, workspace_id uuid not null references workspaces(id), account_id uuid not null, contact_id uuid,
  unique(workspace_id,id),
  foreign key(workspace_id,account_id) references accounts(workspace_id,id),
  foreign key(workspace_id,contact_id) references contacts(workspace_id,id));
create table tasks(id uuid primary key, workspace_id uuid not null references workspaces(id), account_id uuid, opportunity_id uuid,
  foreign key(workspace_id,account_id) references accounts(workspace_id,id),
  foreign key(workspace_id,opportunity_id) references opportunities(workspace_id,id));
create table activities(id uuid primary key, workspace_id uuid not null references workspaces(id), account_id uuid, contact_id uuid, opportunity_id uuid,
  foreign key(workspace_id,account_id) references accounts(workspace_id,id),
  foreign key(workspace_id,contact_id) references contacts(workspace_id,id),
  foreign key(workspace_id,opportunity_id) references opportunities(workspace_id,id));
create table delivery_projects(id uuid primary key, workspace_id uuid not null references workspaces(id), account_id uuid not null, opportunity_id uuid,
  foreign key(workspace_id,account_id) references accounts(workspace_id,id),
  foreign key(workspace_id,opportunity_id) references opportunities(workspace_id,id));

insert into workspaces values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into accounts values
 ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('10000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into contacts values
 ('20000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001'),
 ('20000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','10000000-0000-4000-8000-000000000002');
insert into opportunities values
 ('30000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001');
insert into leads values
 ('40000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001');
insert into tasks values
 ('50000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001');
insert into activities values
 ('60000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001');
insert into delivery_projects values
 ('70000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001');

do $$
begin
  begin
    insert into leads values ('40000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000002',null);
    raise exception 'FAIL: lead accepted account from another workspace';
  exception when foreign_key_violation then null;
  end;
  begin
    insert into opportunities values ('30000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002');
    raise exception 'FAIL: opportunity accepted contact from another workspace';
  exception when foreign_key_violation then null;
  end;
  begin
    insert into tasks values ('50000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',null,'30000000-0000-4000-8000-000000000001');
    raise exception 'FAIL: task accepted opportunity from another workspace';
  exception when foreign_key_violation then null;
  end;
  begin
    insert into activities values ('60000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',null,null,'30000000-0000-4000-8000-000000000001');
    raise exception 'FAIL: activity accepted opportunity from another workspace';
  exception when foreign_key_violation then null;
  end;
  begin
    insert into delivery_projects values ('70000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','10000000-0000-4000-8000-000000000002','30000000-0000-4000-8000-000000000001');
    raise exception 'FAIL: delivery project accepted opportunity from another workspace';
  exception when foreign_key_violation then null;
  end;
  if (select count(*) from leads) <> 1
     or (select count(*) from opportunities) <> 1
     or (select count(*) from tasks) <> 1
     or (select count(*) from activities) <> 1
     or (select count(*) from delivery_projects) <> 1 then
    raise exception 'FAIL: rejected cross-workspace rows changed fixture counts';
  end if;
end $$;

rollback;
