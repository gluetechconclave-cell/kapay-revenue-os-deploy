-- Versioned shared demo snapshots: one immutable template shared by accounts,
-- one tiny assignment row per account. No per-user copies of demo entities.
create table if not exists public.demo_templates (
  id uuid primary key default gen_random_uuid(),
  version text not null unique,
  name text not null,
  scenario jsonb not null,
  is_current boolean not null default false,
  published_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create unique index if not exists demo_templates_one_current_idx
  on public.demo_templates (is_current) where is_current;

create table if not exists public.demo_template_records (
  id uuid primary key default gen_random_uuid(),
  template_id uuid not null references public.demo_templates(id) on delete restrict,
  category text not null,
  record_key text not null,
  title text not null,
  status text not null,
  description text not null default '',
  payload jsonb not null default '{}'::jsonb,
  relationships jsonb not null default '{}'::jsonb,
  sort_order integer not null,
  unique (template_id, record_key),
  unique (template_id, category)
);

create index if not exists demo_template_records_template_order_idx
  on public.demo_template_records (template_id, sort_order);

create table if not exists public.demo_workspaces (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null unique references auth.users(id) on delete cascade,
  template_id uuid not null references public.demo_templates(id) on delete restrict,
  template_version text not null,
  registered_at timestamptz not null,
  assigned_at timestamptz not null default now()
);

create index if not exists demo_workspaces_template_idx
  on public.demo_workspaces (template_id);

alter table public.demo_templates enable row level security;
alter table public.demo_template_records enable row level security;
alter table public.demo_workspaces enable row level security;

drop policy if exists demo_templates_read_authenticated on public.demo_templates;
create policy demo_templates_read_authenticated on public.demo_templates
  for select to authenticated using (
    exists (
      select 1 from public.demo_workspaces w
      where w.template_id = demo_templates.id and w.owner_id = (select auth.uid())
    )
  );

drop policy if exists demo_template_records_read_authenticated on public.demo_template_records;
create policy demo_template_records_read_authenticated on public.demo_template_records
  for select to authenticated using (
    exists (
      select 1 from public.demo_workspaces w
      where w.template_id = demo_template_records.template_id and w.owner_id = (select auth.uid())
    )
  );

drop policy if exists demo_workspaces_select_owner on public.demo_workspaces;
create policy demo_workspaces_select_owner on public.demo_workspaces
  for select to authenticated using (owner_id = (select auth.uid()));

drop policy if exists demo_workspaces_delete_owner on public.demo_workspaces;
create policy demo_workspaces_delete_owner on public.demo_workspaces
  for delete to authenticated using (owner_id = (select auth.uid()));

grant select on public.demo_templates, public.demo_template_records, public.demo_workspaces to authenticated;
grant delete on public.demo_workspaces to authenticated;
revoke all on public.demo_templates, public.demo_template_records, public.demo_workspaces from anon;
revoke insert, update, delete on public.demo_templates, public.demo_template_records from authenticated, anon;

-- Publish one compact baseline snapshot. Future releases insert a new version and
-- atomically move is_current; existing accounts remain pinned to their signup version.
insert into public.demo_templates (version, name, scenario, is_current)
values (
  '2026.12.07.1',
  'KAPAY · Сквозной демонстрационный сценарий',
  jsonb_build_object(
    'label', 'СИНТЕТИЧЕСКИЙ СЦЕНАРИЙ · НЕ ФАКТИЧЕСКИЙ ДОХОД',
    'currency', 'RUB',
    'clicks', 100,
    'conversions', 12,
    'conversion_rate_percent', 12,
    'conversion_value', 18000,
    'commission_potential', 4500,
    'traffic_cost', 1500,
    'net_potential', 3000,
    'formula', 'Потенциальная комиссия 4 500 RUB − условные расходы 1 500 RUB = модельный результат 3 000 RUB',
    'disclaimer', 'Все показатели синтетические и предназначены только для демонстрации. Это не реальные клики, продажи, комиссии, выплаты или гарантия заработка.'
  ),
  true
)
on conflict (version) do nothing;

-- Ensure the newest baseline is current without rewriting its contents.
update public.demo_templates
set is_current = false
where is_current and version <> '2026.12.07.1';

update public.demo_templates
set is_current = true
where version = '2026.12.07.1' and not is_current;

insert into public.demo_template_records
  (template_id, category, record_key, title, status, description, payload, relationships, sort_order)
select
  t.id, v.category, v.record_key, v.title, v.status, v.description,
  v.payload, v.relationships, v.sort_order
from public.demo_templates t
cross join (values
  ('accounts','accounts-01','ООО Северный Маяк','active','Демонстрационная компания — источник CRM-сценария', '{"is_demo":true}'::jsonb, '{}'::jsonb, 10),
  ('contacts','contacts-01','Анна Смирнова · директор по маркетингу','qualified','Контакт компании из CRM', '{"is_demo":true}'::jsonb, '{"account":"accounts-01"}'::jsonb, 20),
  ('leads','leads-01','Запрос на performance-маркетинг','qualified','Лид, связанный с компанией и контактом', '{"is_demo":true}'::jsonb, '{"account":"accounts-01","contact":"contacts-01"}'::jsonb, 30),
  ('opportunities','opportunities-01','Пилот KAPAY Revenue OS · 90 000 RUB','proposal','Сделка в работе; модельная сумма не является доходом', '{"amount":90000,"currency":"RUB","probability":70,"is_demo":true}'::jsonb, '{"account":"accounts-01","contact":"contacts-01","lead":"leads-01"}'::jsonb, 40),
  ('projects','projects-01','Пилот Revenue OS','active','Проект исполнения сделки', '{"is_demo":true}'::jsonb, '{"opportunity":"opportunities-01","account":"accounts-01"}'::jsonb, 50),
  ('tasks','tasks-01','Проверить UTM и события','in_progress','Задача в демонстрационном проекте', '{"is_demo":true}'::jsonb, '{"project":"projects-01","opportunity":"opportunities-01"}'::jsonb, 60),
  ('activities','activities-01','Демонстрация системы','completed','Активность по контакту и сделке', '{"is_demo":true}'::jsonb, '{"account":"accounts-01","contact":"contacts-01","opportunity":"opportunities-01"}'::jsonb, 70),
  ('advertisers','advertisers-01','Demo SaaS Advertiser','active','Синтетический рекламодатель', '{"is_demo":true}'::jsonb, '{}'::jsonb, 80),
  ('offers','offers-01','SaaS · пробный период','active','Демонстрационный оффер', '{"commission_model":"CPA","is_demo":true}'::jsonb, '{}'::jsonb, 90),
  ('campaigns','campaigns-01','SaaS Trial Acquisition · 1 500 RUB','active','Модельный бюджет, не фактическое списание', '{"budget":1500,"currency":"RUB","is_demo":true}'::jsonb, '{"advertiser":"advertisers-01","offer":"offers-01"}'::jsonb, 100),
  ('tracking','tracking-01','KAPAY demo tracking · search','active','Пример tracking-ссылки; не отправляет реальные события', '{"source":"search","is_demo":true}'::jsonb, '{"campaign":"campaigns-01","offer":"offers-01"}'::jsonb, 110),
  ('applications','applications-01','Demo Network Alpha','approved_demo','Синтетическая заявка партнёра', '{"is_demo":true}'::jsonb, '{"offer":"offers-01"}'::jsonb, 120),
  ('content','content-01','Обзор SaaS-инструмента · demo','published_demo','Демонстрационный контент; внешней публикации нет', '{"is_demo":true}'::jsonb, '{"offer":"offers-01","campaign":"campaigns-01"}'::jsonb, 130),
  ('clicks','clicks-01','100 синтетических кликов','synthetic','Агрегированный учебный показатель, не строки реального click ledger', '{"event_count":100,"is_demo":true}'::jsonb, '{"tracking":"tracking-01","campaign":"campaigns-01"}'::jsonb, 140),
  ('conversions','conversions-01','12 конверсий · 18 000 RUB','approved_demo','Агрегированная модельная ценность конверсий', '{"conversion_count":12,"amount":18000,"currency":"RUB","is_demo":true}'::jsonb, '{"click":"clicks-01","tracking":"tracking-01"}'::jsonb, 150),
  ('commissions','commissions-01','Потенциальная комиссия · 4 500 RUB','forecast_only','Модельная комиссия, не финансовая проводка', '{"amount":4500,"currency":"RUB","payable":false,"is_demo":true}'::jsonb, '{"conversion":"conversions-01","offer":"offers-01"}'::jsonb, 160),
  ('payouts','payouts-01','Прогноз · 4 500 RUB · не выплачивается','not_payable','Только прогноз; платёжные операции отключены', '{"amount":4500,"currency":"RUB","payable":false,"is_demo":true}'::jsonb, '{"commission":"commissions-01"}'::jsonb, 170)
) as v(category,record_key,title,status,description,payload,relationships,sort_order)
where t.version = '2026.12.07.1'
on conflict (template_id, record_key) do nothing;

create or replace function private.assign_demo_template(p_owner_id uuid, p_registered_at timestamptz)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_workspace_id uuid;
  v_template_id uuid;
  v_version text;
begin
  if p_owner_id is null or p_registered_at is null then
    raise exception 'demo_assignment_requires_owner_and_registration_date';
  end if;

  select id, version into v_template_id, v_version
  from public.demo_templates
  where is_current
  order by published_at desc
  limit 1;

  -- Demo provisioning is non-critical: never block account registration if no snapshot is published.
  if v_template_id is null then
    return null;
  end if;

  insert into public.demo_workspaces (owner_id, template_id, template_version, registered_at)
  values (p_owner_id, v_template_id, v_version, p_registered_at)
  on conflict (owner_id) do nothing
  returning id into v_workspace_id;

  if v_workspace_id is null then
    select id into v_workspace_id
    from public.demo_workspaces
    where owner_id = p_owner_id;
  end if;

  return v_workspace_id;
end;
$function$;

revoke all on function private.assign_demo_template(uuid,timestamptz) from public, anon, authenticated;

create or replace function public.restore_demo_workspace()
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_owner_id uuid := auth.uid();
  v_registered_at timestamptz;
  v_workspace_id uuid;
begin
  if v_owner_id is null then
    raise exception 'authentication_required';
  end if;

  select created_at into v_registered_at from auth.users where id = v_owner_id;
  v_workspace_id := private.assign_demo_template(v_owner_id, v_registered_at);
  if v_workspace_id is null then
    raise exception 'no_published_demo_template';
  end if;
  return v_workspace_id;
end;
$function$;

revoke all on function public.restore_demo_workspace() from public, anon;
grant execute on function public.restore_demo_workspace() to authenticated;

create or replace function public.get_demo_workspace_bundle()
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $function$
  select coalesce((
    select jsonb_build_object(
      'workspace', jsonb_build_object(
        'id', w.id,
        'owner_id', w.owner_id,
        'template_id', w.template_id,
        'template_version', w.template_version,
        'registered_at', w.registered_at,
        'assigned_at', w.assigned_at,
        'name', t.name,
        'scenario', t.scenario
      ),
      'records', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', r.id,
          'category', r.category,
          'record_key', r.record_key,
          'title', r.title,
          'status', r.status,
          'description', r.description,
          'payload', r.payload,
          'relationships', r.relationships,
          'sort_order', r.sort_order
        ) order by r.sort_order)
        from public.demo_template_records r
        where r.template_id = w.template_id
      ), '[]'::jsonb)
    )
    from public.demo_workspaces w
    join public.demo_templates t on t.id = w.template_id
    where w.owner_id = (select auth.uid())
  ), jsonb_build_object('workspace', null, 'records', '[]'::jsonb));
$function$;

revoke all on function public.get_demo_workspace_bundle() from public, anon;
grant execute on function public.get_demo_workspace_bundle() to authenticated;

create or replace function private.handle_auth_user_demo_seed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  begin
    perform private.assign_demo_template(new.id, new.created_at);
  exception when others then
    -- Demo onboarding is best-effort and must never block the primary Auth signup transaction.
    raise warning 'KAPAY demo assignment skipped (SQLSTATE %)', SQLSTATE;
  end;
  return new;
end;
$function$;

revoke all on function private.handle_auth_user_demo_seed() from public, anon, authenticated;

drop trigger if exists on_auth_user_created_seed_demo on auth.users;
create trigger on_auth_user_created_seed_demo
  after insert on auth.users
  for each row execute function private.handle_auth_user_demo_seed();
