-- Isolated composite-FK contract for workspace-owned relationship graphs.
-- Uses disposable fixture tables only. No Supabase project or production data is touched.
\set ON_ERROR_STOP on
begin;

create table contract_workspaces (
  id uuid primary key
);
create table contract_directions (
  id uuid primary key
);
create table contract_accounts (
  id uuid primary key,
  workspace_id uuid not null references contract_workspaces(id),
  unique (workspace_id, id)
);
create table contract_contacts (
  id uuid primary key,
  workspace_id uuid not null,
  account_id uuid,
  unique (workspace_id, id),
  constraint contract_contacts_account_same_workspace_fk
    foreign key (workspace_id, account_id)
    references contract_accounts(workspace_id, id)
);
create table contract_networks (
  id uuid primary key,
  workspace_id uuid not null,
  direction_id uuid not null references contract_directions(id),
  unique (workspace_id, direction_id, id)
);
create table contract_programs (
  id uuid primary key,
  workspace_id uuid not null,
  direction_id uuid not null references contract_directions(id),
  network_id uuid,
  unique (workspace_id, direction_id, id),
  constraint contract_programs_network_same_workspace_direction_fk
    foreign key (workspace_id, direction_id, network_id)
    references contract_networks(workspace_id, direction_id, id)
);

insert into contract_workspaces values
  ('11111111-1111-4111-8111-111111111111'),
  ('22222222-2222-4222-8222-222222222222');
insert into contract_directions values
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into contract_accounts values
  ('10000000-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111'),
  ('20000000-0000-4000-8000-000000000002','22222222-2222-4222-8222-222222222222');
insert into contract_contacts values
  ('30000000-0000-4000-8000-000000000003','11111111-1111-4111-8111-111111111111','10000000-0000-4000-8000-000000000001'),
  ('40000000-0000-4000-8000-000000000004','22222222-2222-4222-8222-222222222222',null);

insert into contract_networks values
  ('50000000-0000-4000-8000-000000000005','11111111-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
  ('60000000-0000-4000-8000-000000000006','22222222-2222-4222-8222-222222222222','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');

-- Valid same-workspace, same-direction relationship.
insert into contract_programs values
  ('70000000-0000-4000-8000-000000000007','11111111-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','50000000-0000-4000-8000-000000000005');

do $$
begin
  -- CRM relationship cannot cross workspace boundaries.
  begin
    insert into contract_contacts values
      ('80000000-0000-4000-8000-000000000008','22222222-2222-4222-8222-222222222222','10000000-0000-4000-8000-000000000001');
    raise exception 'FAIL: cross-workspace account reference was accepted';
  exception when foreign_key_violation then null;
  end;

  -- Affiliate relationship cannot cross workspace boundaries.
  begin
    insert into contract_programs values
      ('90000000-0000-4000-8000-000000000009','22222222-2222-4222-8222-222222222222','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','50000000-0000-4000-8000-000000000005');
    raise exception 'FAIL: cross-workspace network reference was accepted';
  exception when foreign_key_violation then null;
  end;

  -- Affiliate relationship cannot cross direction boundaries inside one workspace.
  begin
    insert into contract_programs values
      ('a0000000-0000-4000-8000-00000000000a','11111111-1111-4111-8111-111111111111','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','50000000-0000-4000-8000-000000000005');
    raise exception 'FAIL: cross-direction network reference was accepted';
  exception when foreign_key_violation then null;
  end;

  if (select count(*) from contract_contacts) <> 2 then
    raise exception 'FAIL: valid CRM rows were not preserved or invalid cross-workspace row persisted';
  end if;
  if (select count(*) from contract_programs) <> 1 then
    raise exception 'FAIL: valid affiliate row was not preserved or invalid relationship persisted';
  end if;
end $$;

rollback;
