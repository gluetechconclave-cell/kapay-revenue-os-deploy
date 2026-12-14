
create extension if not exists pgcrypto;

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table public.directions (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  description text,
  is_active boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint directions_code_format check (code ~ '^DIR-[0-9]{2}$')
);

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  avatar_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table private.user_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null check (role in ('admin','direction_manager','specialist','viewer')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table private.direction_memberships (
  user_id uuid not null references auth.users(id) on delete cascade,
  direction_id uuid not null references public.directions(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, direction_id)
);

create table public.accounts (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  website text,
  industry text,
  company_size text,
  country text,
  city text,
  notes text,
  status text not null default 'prospect' check (status in ('prospect','active','inactive','former')),
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.contacts (
  id uuid primary key default gen_random_uuid(),
  account_id uuid references public.accounts(id) on delete set null,
  full_name text not null,
  email text,
  phone text,
  job_title text,
  notes text,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.leads (
  id uuid primary key default gen_random_uuid(),
  direction_id uuid not null references public.directions(id),
  account_id uuid references public.accounts(id) on delete set null,
  contact_id uuid references public.contacts(id) on delete set null,
  title text not null,
  source text,
  status text not null default 'new' check (status in ('new','qualified','in_progress','converted','lost')),
  score integer check (score between 0 and 100),
  owner_id uuid references auth.users(id) on delete set null,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.opportunities (
  id uuid primary key default gen_random_uuid(),
  direction_id uuid not null references public.directions(id),
  account_id uuid not null references public.accounts(id),
  contact_id uuid references public.contacts(id) on delete set null,
  title text not null,
  stage text not null default 'new' check (stage in ('new','discovery','proposal','negotiation','won','lost')),
  amount numeric(14,2) not null default 0 check (amount >= 0),
  currency char(3) not null default 'USD',
  probability integer not null default 10 check (probability between 0 and 100),
  expected_close_date date,
  owner_id uuid references auth.users(id) on delete set null,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.activities (
  id uuid primary key default gen_random_uuid(),
  direction_id uuid not null references public.directions(id),
  account_id uuid references public.accounts(id) on delete set null,
  contact_id uuid references public.contacts(id) on delete set null,
  opportunity_id uuid references public.opportunities(id) on delete set null,
  activity_type text not null check (activity_type in ('call','email','meeting','message','note','other')),
  subject text not null,
  details text,
  occurred_at timestamptz not null default now(),
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create table public.tasks (
  id uuid primary key default gen_random_uuid(),
  direction_id uuid not null references public.directions(id),
  account_id uuid references public.accounts(id) on delete set null,
  opportunity_id uuid references public.opportunities(id) on delete set null,
  title text not null,
  description text,
  status text not null default 'todo' check (status in ('todo','in_progress','done','cancelled')),
  priority text not null default 'normal' check (priority in ('low','normal','high','urgent')),
  assigned_to uuid references auth.users(id) on delete set null,
  due_at timestamptz,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.offers (
  id uuid primary key default gen_random_uuid(),
  direction_id uuid not null references public.directions(id),
  name text not null,
  description text,
  price numeric(14,2) not null default 0 check (price >= 0),
  currency char(3) not null default 'USD',
  billing_model text not null default 'one_time' check (billing_model in ('one_time','monthly','usage_based','custom')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.delivery_projects (
  id uuid primary key default gen_random_uuid(),
  direction_id uuid not null references public.directions(id),
  account_id uuid not null references public.accounts(id),
  opportunity_id uuid references public.opportunities(id) on delete set null,
  offer_id uuid references public.offers(id) on delete set null,
  name text not null,
  status text not null default 'planned' check (status in ('planned','active','on_hold','completed','cancelled')),
  start_date date,
  end_date date,
  owner_id uuid references auth.users(id) on delete set null,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.touchpoints (
  id uuid primary key default gen_random_uuid(),
  direction_id uuid not null references public.directions(id),
  account_id uuid references public.accounts(id) on delete set null,
  contact_id uuid references public.contacts(id) on delete set null,
  channel text not null,
  source text,
  campaign text,
  external_ref text,
  occurred_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create table public.audit_log (
  id bigint generated always as identity primary key,
  direction_id uuid references public.directions(id) on delete set null,
  actor_id uuid references auth.users(id) on delete set null,
  entity_table text not null,
  entity_id uuid,
  action text not null,
  changed_at timestamptz not null default now(),
  metadata jsonb not null default '{}'::jsonb
);

create index leads_direction_status_idx on public.leads(direction_id,status);
create index leads_owner_idx on public.leads(owner_id);
create index opportunities_direction_stage_idx on public.opportunities(direction_id,stage);
create index opportunities_account_idx on public.opportunities(account_id);
create index tasks_direction_status_due_idx on public.tasks(direction_id,status,due_at);
create index tasks_assignee_idx on public.tasks(assigned_to);
create index activities_direction_occurred_idx on public.activities(direction_id,occurred_at desc);
create index contacts_account_idx on public.contacts(account_id);
create index delivery_projects_direction_status_idx on public.delivery_projects(direction_id,status);
create index touchpoints_direction_occurred_idx on public.touchpoints(direction_id,occurred_at desc);

create or replace function private.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from private.user_roles r
    where r.user_id = (select auth.uid()) and r.role = 'admin'
  );
$$;

create or replace function private.has_direction_access(p_direction_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.is_admin() or exists (
    select 1 from private.direction_memberships m
    where m.user_id = (select auth.uid()) and m.direction_id = p_direction_id
  );
$$;

create or replace function private.can_edit_direction(p_direction_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.is_admin() or exists (
    select 1
    from private.direction_memberships m
    join private.user_roles r on r.user_id = m.user_id
    where m.user_id = (select auth.uid())
      and m.direction_id = p_direction_id
      and r.role in ('direction_manager','specialist')
  );
$$;

create or replace function private.can_edit_any_direction()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.is_admin() or exists (
    select 1 from private.user_roles r
    where r.user_id = (select auth.uid())
      and r.role in ('direction_manager','specialist')
  );
$$;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, full_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', ''))
  on conflict (id) do nothing;
  return new;
end;
$$;

create trigger on_auth_user_created
after insert on auth.users
for each row execute procedure public.handle_new_user();

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger directions_set_updated_at before update on public.directions for each row execute procedure public.set_updated_at();
create trigger profiles_set_updated_at before update on public.profiles for each row execute procedure public.set_updated_at();
create trigger accounts_set_updated_at before update on public.accounts for each row execute procedure public.set_updated_at();
create trigger contacts_set_updated_at before update on public.contacts for each row execute procedure public.set_updated_at();
create trigger leads_set_updated_at before update on public.leads for each row execute procedure public.set_updated_at();
create trigger opportunities_set_updated_at before update on public.opportunities for each row execute procedure public.set_updated_at();
create trigger tasks_set_updated_at before update on public.tasks for each row execute procedure public.set_updated_at();
create trigger offers_set_updated_at before update on public.offers for each row execute procedure public.set_updated_at();
create trigger delivery_projects_set_updated_at before update on public.delivery_projects for each row execute procedure public.set_updated_at();

alter table public.directions enable row level security;
alter table public.profiles enable row level security;
alter table public.accounts enable row level security;
alter table public.contacts enable row level security;
alter table public.leads enable row level security;
alter table public.opportunities enable row level security;
alter table public.activities enable row level security;
alter table public.tasks enable row level security;
alter table public.offers enable row level security;
alter table public.delivery_projects enable row level security;
alter table public.touchpoints enable row level security;
alter table public.audit_log enable row level security;
alter table private.user_roles enable row level security;
alter table private.direction_memberships enable row level security;

revoke all on all tables in schema public from anon;
revoke all on all tables in schema private from anon, authenticated;
grant select, insert, update, delete on public.directions, public.profiles, public.accounts, public.contacts, public.leads, public.opportunities, public.activities, public.tasks, public.offers, public.delivery_projects, public.touchpoints to authenticated;
grant select on public.audit_log to authenticated;
grant usage, select on all sequences in schema public to authenticated;
grant execute on function private.is_admin() to authenticated;
grant execute on function private.has_direction_access(uuid) to authenticated;
grant execute on function private.can_edit_direction(uuid) to authenticated;
grant execute on function private.can_edit_any_direction() to authenticated;

create policy directions_read on public.directions for select to authenticated using (true);
create policy directions_admin_write on public.directions for all to authenticated using ((select private.is_admin())) with check ((select private.is_admin()));

create policy profiles_read_self_or_admin on public.profiles for select to authenticated using (id = (select auth.uid()) or (select private.is_admin()));
create policy profiles_update_self on public.profiles for update to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));

create policy accounts_read_authenticated on public.accounts for select to authenticated using ((select auth.uid()) is not null);
create policy accounts_insert_staff on public.accounts for insert to authenticated with check ((select private.can_edit_any_direction()));
create policy accounts_update_staff on public.accounts for update to authenticated using ((select private.can_edit_any_direction())) with check ((select private.can_edit_any_direction()));
create policy accounts_delete_admin on public.accounts for delete to authenticated using ((select private.is_admin()));

create policy contacts_read_authenticated on public.contacts for select to authenticated using ((select auth.uid()) is not null);
create policy contacts_insert_staff on public.contacts for insert to authenticated with check ((select private.can_edit_any_direction()));
create policy contacts_update_staff on public.contacts for update to authenticated using ((select private.can_edit_any_direction())) with check ((select private.can_edit_any_direction()));
create policy contacts_delete_admin on public.contacts for delete to authenticated using ((select private.is_admin()));

create policy leads_read_direction on public.leads for select to authenticated using ((select private.has_direction_access(direction_id)));
create policy leads_insert_direction on public.leads for insert to authenticated with check ((select private.can_edit_direction(direction_id)));
create policy leads_update_direction on public.leads for update to authenticated using ((select private.can_edit_direction(direction_id))) with check ((select private.can_edit_direction(direction_id)));
create policy leads_delete_direction on public.leads for delete to authenticated using ((select private.can_edit_direction(direction_id)));

create policy opportunities_read_direction on public.opportunities for select to authenticated using ((select private.has_direction_access(direction_id)));
create policy opportunities_insert_direction on public.opportunities for insert to authenticated with check ((select private.can_edit_direction(direction_id)));
create policy opportunities_update_direction on public.opportunities for update to authenticated using ((select private.can_edit_direction(direction_id))) with check ((select private.can_edit_direction(direction_id)));
create policy opportunities_delete_direction on public.opportunities for delete to authenticated using ((select private.can_edit_direction(direction_id)));

create policy activities_read_direction on public.activities for select to authenticated using ((select private.has_direction_access(direction_id)));
create policy activities_insert_direction on public.activities for insert to authenticated with check ((select private.can_edit_direction(direction_id)));
create policy activities_update_direction on public.activities for update to authenticated using ((select private.can_edit_direction(direction_id))) with check ((select private.can_edit_direction(direction_id)));
create policy activities_delete_direction on public.activities for delete to authenticated using ((select private.can_edit_direction(direction_id)));

create policy tasks_read_direction on public.tasks for select to authenticated using ((select private.has_direction_access(direction_id)));
create policy tasks_insert_direction on public.tasks for insert to authenticated with check ((select private.can_edit_direction(direction_id)));
create policy tasks_update_direction on public.tasks for update to authenticated using ((select private.can_edit_direction(direction_id))) with check ((select private.can_edit_direction(direction_id)));
create policy tasks_delete_direction on public.tasks for delete to authenticated using ((select private.can_edit_direction(direction_id)));

create policy offers_read_direction on public.offers for select to authenticated using ((select private.has_direction_access(direction_id)));
create policy offers_insert_direction on public.offers for insert to authenticated with check ((select private.can_edit_direction(direction_id)));
create policy offers_update_direction on public.offers for update to authenticated using ((select private.can_edit_direction(direction_id))) with check ((select private.can_edit_direction(direction_id)));
create policy offers_delete_direction on public.offers for delete to authenticated using ((select private.can_edit_direction(direction_id)));

create policy delivery_projects_read_direction on public.delivery_projects for select to authenticated using ((select private.has_direction_access(direction_id)));
create policy delivery_projects_insert_direction on public.delivery_projects for insert to authenticated with check ((select private.can_edit_direction(direction_id)));
create policy delivery_projects_update_direction on public.delivery_projects for update to authenticated using ((select private.can_edit_direction(direction_id))) with check ((select private.can_edit_direction(direction_id)));
create policy delivery_projects_delete_direction on public.delivery_projects for delete to authenticated using ((select private.can_edit_direction(direction_id)));

create policy touchpoints_read_direction on public.touchpoints for select to authenticated using ((select private.has_direction_access(direction_id)));
create policy touchpoints_insert_direction on public.touchpoints for insert to authenticated with check ((select private.can_edit_direction(direction_id)));
create policy touchpoints_update_direction on public.touchpoints for update to authenticated using ((select private.can_edit_direction(direction_id))) with check ((select private.can_edit_direction(direction_id)));
create policy touchpoints_delete_direction on public.touchpoints for delete to authenticated using ((select private.can_edit_direction(direction_id)));

create policy audit_log_admin_read on public.audit_log for select to authenticated using ((select private.is_admin()));

insert into public.directions (code, name, description, sort_order) values
('DIR-01','Digital Ads & Traffic','Яндекс Директ, Google Ads и платный трафик',1),
('DIR-02','Analytics & Tracking','Веб-аналитика, события, атрибуция и отчётность',2),
('DIR-03','SEO & Website Growth','SEO, CRO и развитие сайтов',3),
('DIR-04','AI & Business Automation','ИИ-решения и автоматизация бизнес-процессов',4),
('DIR-05','Publisher / Platform Monetization','Монетизация рекламного инвентаря и платформ',5)
on conflict (code) do nothing;
