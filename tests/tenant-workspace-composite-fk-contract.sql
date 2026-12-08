-- Isolated composite-FK contract for tenant-owned CRM graph.
-- PostgreSQL 17 ephemeral database only. No production objects or data.
\set ON_ERROR_STOP on
begin;

create table public.workspaces (
  id uuid primary key
);

create table public.accounts (
  id uuid primary key,
  workspace_id uuid not null references public.workspaces(id),
  name text not null,
  unique (workspace_id,id)
);

create table public.contacts (
  id uuid primary key,
  workspace_id uuid not null references public.workspaces(id),
  account_id uuid,
  unique (workspace_id,id),
  constraint contacts_account_same_workspace_fk
    foreign key (workspace_id,account_id)
    references public.accounts(workspace_id,id)
);

create table public.opportunities (
  id uuid primary key,
  workspace_id uuid not null references public.workspaces(id),
  account_id uuid,
  contact_id uuid,
  unique (workspace_id,id),
  constraint opportunities_account_same_workspace_fk
    foreign key (workspace_id,account_id)
    references public.accounts(workspace_id,id),
  constraint opportunities_contact_same_workspace_fk
    foreign key (workspace_id,contact_id)
    references public.contacts(workspace_id,id)
);

create table public.tasks (
  id uuid primary key,
  workspace_id uuid not null references public.workspaces(id),
  opportunity_id uuid,
  unique (workspace_id,id),
  constraint tasks_opportunity_same_workspace_fk
    foreign key (workspace_id,opportunity_id)
    references public.opportunities(workspace_id,id)
);

insert into public.workspaces values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');

insert into public.accounts values
 ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Workspace A account'),
 ('10000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','Workspace B account');

insert into public.contacts values
 ('20000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001');

insert into public.opportunities values
 ('30000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001');

insert into public.tasks values
 ('40000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','30000000-0000-4000-8000-000000000001');

-- Valid same-workspace optional references may be NULL.
insert into public.contacts values
 ('20000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',null);
insert into public.opportunities values
 ('30000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',null,null);
insert into public.tasks values
 ('40000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',null);

-- A contact in A cannot reference an account in B.
do $$
begin
  begin
    insert into public.contacts(id,workspace_id,account_id)
    values ('20000000-0000-4000-8000-000000000003',
            'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
            '10000000-0000-4000-8000-000000000002');
    raise exception 'FAIL: cross-workspace contact/account edge accepted';
  exception when foreign_key_violation then null;
  end;
end $$;

-- An opportunity in A cannot reference a contact in B, even if its account is NULL.
do $$
begin
  begin
    insert into public.opportunities(id,workspace_id,contact_id)
    values ('30000000-0000-4000-8000-000000000003',
            'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
            '20000000-0000-4000-8000-000000000002');
    raise exception 'FAIL: cross-workspace opportunity/contact edge accepted';
  exception when foreign_key_violation then null;
  end;
end $$;

-- A task in B cannot reference an opportunity in A.
do $$
begin
  begin
    insert into public.tasks(id,workspace_id,opportunity_id)
    values ('40000000-0000-4000-8000-000000000003',
            'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
            '30000000-0000-4000-8000-000000000001');
    raise exception 'FAIL: cross-workspace task/opportunity edge accepted';
  exception when foreign_key_violation then null;
  end;
end $$;

do $$
begin
  if (select count(*) from public.accounts) <> 2
     or (select count(*) from public.contacts) <> 2
     or (select count(*) from public.opportunities) <> 2
     or (select count(*) from public.tasks) <> 2 then
    raise exception 'FAIL: valid fixture counts changed after rejected cross-workspace writes';
  end if;
end $$;

rollback;
