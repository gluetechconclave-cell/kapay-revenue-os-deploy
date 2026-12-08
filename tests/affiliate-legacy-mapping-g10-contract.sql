-- G10 legacy ownership registry and catalogue-copy isolation contract.
-- Runs only in disposable PostgreSQL. No Supabase schema is referenced.
begin;
create schema legacy_mapping_g10;

create table legacy_mapping_g10.workspaces (
  id uuid primary key,
  name text not null
);
insert into legacy_mapping_g10.workspaces values
 ('10000000-0000-4000-8000-000000000001','restricted-legacy'),
 ('20000000-0000-4000-8000-000000000002','customer-b');

create table legacy_mapping_g10.source_rows (
  source_table text not null check (source_table in (
    'affiliate_programs','affiliate_offers','affiliate_advertisers',
    'affiliate_networks','affiliate_campaigns','affiliate_content',
    'affiliate_applications','affiliate_payout_routes'
  )),
  source_id uuid not null,
  source_direction text not null,
  primary key(source_table,source_id)
);
insert into legacy_mapping_g10.source_rows values
 ('affiliate_programs','30000000-0000-4000-8000-000000000003','DIR-06'),
 ('affiliate_offers','40000000-0000-4000-8000-000000000004','DIR-06');

create table legacy_mapping_g10.mapping_decisions (
  source_table text not null,
  source_id uuid not null,
  status text not null default 'pending'
    check(status in ('pending','approved','rejected')),
  target_workspace_id uuid references legacy_mapping_g10.workspaces(id),
  decision_reason text,
  evidence_reference text,
  reviewed_by uuid,
  reviewed_at timestamptz,
  publication_status text not null default 'restricted'
    check(publication_status in ('restricted','public_catalog')),
  rights_verified boolean not null default false,
  primary key(source_table,source_id),
  foreign key(source_table,source_id)
    references legacy_mapping_g10.source_rows(source_table,source_id),
  check (
    (status='pending' and target_workspace_id is null and reviewed_by is null and reviewed_at is null)
    or
    (status in ('approved','rejected') and target_workspace_id is not null
      and reviewed_by is not null and reviewed_at is not null
      and decision_reason is not null and length(trim(decision_reason))>0
      and evidence_reference is not null and length(trim(evidence_reference))>0)
  ),
  check (publication_status<>'public_catalog' or rights_verified=true)
);

create table legacy_mapping_g10.tenant_records (
  workspace_id uuid not null references legacy_mapping_g10.workspaces(id),
  source_table text not null,
  source_id uuid not null,
  primary key(workspace_id,source_table,source_id),
  foreign key(source_table,source_id)
    references legacy_mapping_g10.source_rows(source_table,source_id)
);

create table legacy_mapping_g10.catalog_copies (
  id uuid primary key,
  workspace_id uuid not null references legacy_mapping_g10.workspaces(id),
  source_table text not null,
  source_id uuid not null,
  copied_from_workspace_id uuid not null references legacy_mapping_g10.workspaces(id),
  unique(workspace_id,source_table,source_id),
  foreign key(copied_from_workspace_id,source_table,source_id)
    references legacy_mapping_g10.tenant_records(workspace_id,source_table,source_id)
);

create function legacy_mapping_g10.apply_approved_mapping(p_table text,p_id uuid)
returns uuid language plpgsql as $$
declare m legacy_mapping_g10.mapping_decisions%rowtype;
begin
 select * into m from legacy_mapping_g10.mapping_decisions
 where source_table=p_table and source_id=p_id for update;
 if not found or m.status<>'approved' then
   raise exception 'mapping_not_approved';
 end if;
 insert into legacy_mapping_g10.tenant_records(workspace_id,source_table,source_id)
 values(m.target_workspace_id,m.source_table,m.source_id)
 on conflict do nothing;
 return m.target_workspace_id;
end $$;

create function legacy_mapping_g10.copy_catalog_entry(
 p_table text,p_id uuid,p_target_workspace uuid,p_new_id uuid
) returns uuid language plpgsql as $$
declare source_workspace uuid;
begin
 select workspace_id into source_workspace
 from legacy_mapping_g10.tenant_records
 where source_table=p_table and source_id=p_id;
 if source_workspace is null then raise exception 'source_not_mapped'; end if;
 if source_workspace=p_target_workspace then raise exception 'copy_target_must_differ'; end if;
 if not exists (
   select 1 from legacy_mapping_g10.mapping_decisions
   where source_table=p_table and source_id=p_id
     and status='approved' and publication_status='public_catalog' and rights_verified
 ) then raise exception 'catalogue_rights_not_verified'; end if;
 insert into legacy_mapping_g10.catalog_copies(id,workspace_id,source_table,source_id,copied_from_workspace_id)
 values(p_new_id,p_target_workspace,p_table,p_id,source_workspace);
 return p_new_id;
end $$;

do $$
declare wid uuid;
begin
 insert into legacy_mapping_g10.mapping_decisions(source_table,source_id)
 values('affiliate_programs','30000000-0000-4000-8000-000000000003');

 begin
   perform legacy_mapping_g10.apply_approved_mapping('affiliate_programs','30000000-0000-4000-8000-000000000003');
   raise exception 'pending_mapping_was_applied';
 exception when others then
   if sqlerrm='pending_mapping_was_applied' then raise; end if;
 end;

 update legacy_mapping_g10.mapping_decisions
 set status='approved',
     target_workspace_id='10000000-0000-4000-8000-000000000001',
     decision_reason='verified legacy custodian decision',
     evidence_reference='evidence://approved-record-1',
     reviewed_by='90000000-0000-4000-8000-000000000009',
     reviewed_at=now()
 where source_table='affiliate_programs'
   and source_id='30000000-0000-4000-8000-000000000003';
 wid:=legacy_mapping_g10.apply_approved_mapping('affiliate_programs','30000000-0000-4000-8000-000000000003');
 if wid<>'10000000-0000-4000-8000-000000000001' then
   raise exception 'approved_mapping_target_mismatch';
 end if;

 -- Approval alone is insufficient to publish or copy a potentially confidential record.
 begin
   perform legacy_mapping_g10.copy_catalog_entry(
    'affiliate_programs','30000000-0000-4000-8000-000000000003',
    '20000000-0000-4000-8000-000000000002',
    '50000000-0000-4000-8000-000000000005');
   raise exception 'unverified_catalogue_copy_was_allowed';
 exception when others then
   if sqlerrm='unverified_catalogue_copy_was_allowed' then raise; end if;
 end;

 update legacy_mapping_g10.mapping_decisions
 set publication_status='public_catalog',rights_verified=true
 where source_table='affiliate_programs'
   and source_id='30000000-0000-4000-8000-000000000003';

 perform legacy_mapping_g10.copy_catalog_entry(
  'affiliate_programs','30000000-0000-4000-8000-000000000003',
  '20000000-0000-4000-8000-000000000002',
  '50000000-0000-4000-8000-000000000005');

 if not exists (
   select 1 from legacy_mapping_g10.catalog_copies
   where workspace_id='20000000-0000-4000-8000-000000000002'
     and copied_from_workspace_id='10000000-0000-4000-8000-000000000001'
 ) then raise exception 'tenant_scoped_catalogue_copy_missing'; end if;

 -- Copy is a distinct tenant-scoped record; it does not grant cross-workspace FK access.
 if exists (
   select 1 from legacy_mapping_g10.catalog_copies c
   join legacy_mapping_g10.tenant_records t
     on t.workspace_id=c.workspace_id and t.source_table=c.source_table and t.source_id=c.source_id
   where c.workspace_id<>'10000000-0000-4000-8000-000000000001'
 ) then raise exception 'cross_workspace_source_link_detected'; end if;

 -- Rejected decisions must remain unapplied.
 insert into legacy_mapping_g10.mapping_decisions(
  source_table,source_id,status,target_workspace_id,decision_reason,evidence_reference,
  reviewed_by,reviewed_at
 ) values(
  'affiliate_offers','40000000-0000-4000-8000-000000000004','rejected',
  '10000000-0000-4000-8000-000000000001','ownership not proven',
  'evidence://rejected-record-2','90000000-0000-4000-8000-000000000009',now()
 );
 begin
   perform legacy_mapping_g10.apply_approved_mapping('affiliate_offers','40000000-0000-4000-8000-000000000004');
   raise exception 'rejected_mapping_was_applied';
 exception when others then
   if sqlerrm='rejected_mapping_was_applied' then raise; end if;
 end;
end $$;
rollback;
