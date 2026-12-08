-- KAPAY Revenue OS — additive CRM tenant columns and relational guards.
-- REVIEW DRAFT ONLY. Keep outside supabase/migrations/ until explicitly approved.
-- Preconditions: WORKSPACE-IDENTITY-CORE-DRAFT.sql has been reviewed and applied
-- to an isolated Supabase-compatible database. Never run directly on Production.
-- No backfill is performed here. All workspace_id columns remain nullable.

do $preflight$
begin
  if to_regclass('public.workspaces') is null then
    raise exception 'workspace_identity_core_missing';
  end if;
  if to_regclass('public.accounts') is null
     or to_regclass('public.contacts') is null
     or to_regclass('public.leads') is null
     or to_regclass('public.opportunities') is null
     or to_regclass('public.tasks') is null
     or to_regclass('public.activities') is null
     or to_regclass('public.delivery_projects') is null then
    raise exception 'crm_core_schema_incomplete';
  end if;
end
$preflight$;

alter table public.accounts add column if not exists workspace_id uuid;
alter table public.contacts add column if not exists workspace_id uuid;
alter table public.leads add column if not exists workspace_id uuid;
alter table public.opportunities add column if not exists workspace_id uuid;
alter table public.tasks add column if not exists workspace_id uuid;
alter table public.activities add column if not exists workspace_id uuid;
alter table public.delivery_projects add column if not exists workspace_id uuid;

-- Parent workspace references. NOT VALID allows legacy NULLs while ensuring
-- new non-NULL references are checked immediately.
do $constraints$
begin
  if not exists (select 1 from pg_constraint where conname='accounts_workspace_id_fkey' and conrelid='public.accounts'::regclass) then
    alter table public.accounts add constraint accounts_workspace_id_fkey
      foreign key (workspace_id) references public.workspaces(id) on delete restrict not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='contacts_workspace_id_fkey' and conrelid='public.contacts'::regclass) then
    alter table public.contacts add constraint contacts_workspace_id_fkey
      foreign key (workspace_id) references public.workspaces(id) on delete restrict not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='leads_workspace_id_fkey' and conrelid='public.leads'::regclass) then
    alter table public.leads add constraint leads_workspace_id_fkey
      foreign key (workspace_id) references public.workspaces(id) on delete restrict not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='opportunities_workspace_id_fkey' and conrelid='public.opportunities'::regclass) then
    alter table public.opportunities add constraint opportunities_workspace_id_fkey
      foreign key (workspace_id) references public.workspaces(id) on delete restrict not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='tasks_workspace_id_fkey' and conrelid='public.tasks'::regclass) then
    alter table public.tasks add constraint tasks_workspace_id_fkey
      foreign key (workspace_id) references public.workspaces(id) on delete restrict not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='activities_workspace_id_fkey' and conrelid='public.activities'::regclass) then
    alter table public.activities add constraint activities_workspace_id_fkey
      foreign key (workspace_id) references public.workspaces(id) on delete restrict not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='delivery_projects_workspace_id_fkey' and conrelid='public.delivery_projects'::regclass) then
    alter table public.delivery_projects add constraint delivery_projects_workspace_id_fkey
      foreign key (workspace_id) references public.workspaces(id) on delete restrict not valid;
  end if;
end
$constraints$;

-- Required referenced keys for composite tenant foreign keys.
create unique index if not exists accounts_workspace_id_id_uidx on public.accounts(workspace_id,id);
create unique index if not exists contacts_workspace_id_id_uidx on public.contacts(workspace_id,id);
create unique index if not exists opportunities_workspace_id_id_uidx on public.opportunities(workspace_id,id);

-- Composite references preserve same-workspace integrity for fully non-NULL keys.
-- IMPORTANT: while workspace_id is nullable, MATCH SIMPLE allows rows with
-- workspace_id=NULL to bypass these composite FKs. They are NOT tenant isolation.
-- Before exposing tenant data: backfill every in-scope row, set workspace_id
-- NOT NULL, validate all constraints, and enable independent membership-based RLS.
do $relational$
begin
  if not exists (select 1 from pg_constraint where conname='contacts_account_same_workspace_fk' and conrelid='public.contacts'::regclass) then
    alter table public.contacts add constraint contacts_account_same_workspace_fk
      foreign key (workspace_id,account_id) references public.accounts(workspace_id,id) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='leads_account_same_workspace_fk' and conrelid='public.leads'::regclass) then
    alter table public.leads add constraint leads_account_same_workspace_fk
      foreign key (workspace_id,account_id) references public.accounts(workspace_id,id) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='leads_contact_same_workspace_fk' and conrelid='public.leads'::regclass) then
    alter table public.leads add constraint leads_contact_same_workspace_fk
      foreign key (workspace_id,contact_id) references public.contacts(workspace_id,id) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='opportunities_account_same_workspace_fk' and conrelid='public.opportunities'::regclass) then
    alter table public.opportunities add constraint opportunities_account_same_workspace_fk
      foreign key (workspace_id,account_id) references public.accounts(workspace_id,id) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='opportunities_contact_same_workspace_fk' and conrelid='public.opportunities'::regclass) then
    alter table public.opportunities add constraint opportunities_contact_same_workspace_fk
      foreign key (workspace_id,contact_id) references public.contacts(workspace_id,id) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='tasks_account_same_workspace_fk' and conrelid='public.tasks'::regclass) then
    alter table public.tasks add constraint tasks_account_same_workspace_fk
      foreign key (workspace_id,account_id) references public.accounts(workspace_id,id) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='tasks_opportunity_same_workspace_fk' and conrelid='public.tasks'::regclass) then
    alter table public.tasks add constraint tasks_opportunity_same_workspace_fk
      foreign key (workspace_id,opportunity_id) references public.opportunities(workspace_id,id) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='activities_account_same_workspace_fk' and conrelid='public.activities'::regclass) then
    alter table public.activities add constraint activities_account_same_workspace_fk
      foreign key (workspace_id,account_id) references public.accounts(workspace_id,id) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='activities_contact_same_workspace_fk' and conrelid='public.activities'::regclass) then
    alter table public.activities add constraint activities_contact_same_workspace_fk
      foreign key (workspace_id,contact_id) references public.contacts(workspace_id,id) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='activities_opportunity_same_workspace_fk' and conrelid='public.activities'::regclass) then
    alter table public.activities add constraint activities_opportunity_same_workspace_fk
      foreign key (workspace_id,opportunity_id) references public.opportunities(workspace_id,id) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='delivery_projects_account_same_workspace_fk' and conrelid='public.delivery_projects'::regclass) then
    alter table public.delivery_projects add constraint delivery_projects_account_same_workspace_fk
      foreign key (workspace_id,account_id) references public.accounts(workspace_id,id) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='delivery_projects_opportunity_same_workspace_fk' and conrelid='public.delivery_projects'::regclass) then
    alter table public.delivery_projects add constraint delivery_projects_opportunity_same_workspace_fk
      foreign key (workspace_id,opportunity_id) references public.opportunities(workspace_id,id) not valid;
  end if;
end
$relational$;

-- Deliberately NOT included in this cut:
-- * delivery_projects.offer_id -> public.offers (separate ownership proof required);
-- * touchpoints (derive scope from verified parent graph, no direct creator);
-- * affiliate catalogue/events (separate owner/visibility contract);
-- * audit_log (platform-only; no workspace_id);
-- * personal financial/tax/payment tables (remain user-scoped).
--
-- After explicit reviewed mapping and relationship preflight, validate:
-- alter table ... validate constraint ...;
-- Only after all validations, enable workspace RLS, test cross-workspace denial,
-- and then consider NOT NULL. No policy or feature flag is enabled by this draft.
