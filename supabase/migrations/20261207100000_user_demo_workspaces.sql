-- Per-user demonstration workspace, seeded automatically on auth.users INSERT.
-- Demo rows are isolated from production business tables and financial ledgers.
create table if not exists public.demo_workspaces (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null unique references auth.users(id) on delete cascade,
  name text not null default 'Демонстрационный сценарий KAPAY',
  scenario jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.demo_records (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.demo_workspaces(id) on delete cascade,
  category text not null,
  record_key text not null,
  title text not null,
  status text not null,
  description text not null default '',
  payload jsonb not null default '{}'::jsonb,
  relationships jsonb not null default '{}'::jsonb,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  unique (workspace_id, record_key)
);

create index if not exists demo_records_workspace_category_idx
  on public.demo_records (workspace_id, category, sort_order);

alter table public.demo_workspaces enable row level security;
alter table public.demo_records enable row level security;

drop policy if exists demo_workspaces_select_owner on public.demo_workspaces;
create policy demo_workspaces_select_owner on public.demo_workspaces
  for select to authenticated using (owner_id = (select auth.uid()));

drop policy if exists demo_workspaces_delete_owner on public.demo_workspaces;
create policy demo_workspaces_delete_owner on public.demo_workspaces
  for delete to authenticated using (owner_id = (select auth.uid()));

drop policy if exists demo_records_select_owner on public.demo_records;
create policy demo_records_select_owner on public.demo_records
  for select to authenticated using (
    exists (
      select 1 from public.demo_workspaces w
      where w.id = demo_records.workspace_id and w.owner_id = (select auth.uid())
    )
  );

drop policy if exists demo_records_delete_owner on public.demo_records;
create policy demo_records_delete_owner on public.demo_records
  for delete to authenticated using (
    exists (
      select 1 from public.demo_workspaces w
      where w.id = demo_records.workspace_id and w.owner_id = (select auth.uid())
    )
  );

grant select, delete on public.demo_workspaces to authenticated;
grant select, delete on public.demo_records to authenticated;
revoke all on public.demo_workspaces from anon;
revoke all on public.demo_records from anon;

create or replace function private.seed_demo_workspace(p_owner_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_workspace_id uuid;
begin
  if p_owner_id is null then
    raise exception 'owner_id_required';
  end if;

  insert into public.demo_workspaces (owner_id, name, scenario)
  values (
    p_owner_id,
    'Демонстрационный сценарий KAPAY',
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
      'formula', 'Потенциальная комиссия 4 500 RUB − условные расходы на трафик 1 500 RUB = модельный результат 3 000 RUB',
      'disclaimer', 'Все показатели вымышлены и предназначены только для демонстрации. Это не реальные клики, продажи, комиссии, выплаты или гарантия заработка.'
    )
  )
  on conflict (owner_id) do nothing
  returning id into v_workspace_id;

  if v_workspace_id is null then
    select id into v_workspace_id
    from public.demo_workspaces
    where owner_id = p_owner_id;
  end if;

  if not exists (select 1 from public.demo_records where workspace_id = v_workspace_id) then
    insert into public.demo_records
      (workspace_id, category, record_key, title, status, description, payload, relationships, sort_order)
    select
      v_workspace_id,
      c.category,
      c.category || '-' || lpad(i.ordinality::text, 2, '0'),
      i.title,
      case
        when c.category = 'accounts' then (array['active','prospect','active','inactive','prospect'])[i.ordinality::integer]
        when c.category = 'contacts' then (array['qualified','new','in_progress','qualified','new'])[i.ordinality::integer]
        when c.category = 'leads' then (array['converted','qualified','in_progress','new','lost'])[i.ordinality::integer]
        when c.category = 'opportunities' then (array['proposal','discovery','negotiation','won','new'])[i.ordinality::integer]
        when c.category = 'tasks' then (array['done','in_progress','todo','blocked','todo'])[i.ordinality::integer]
        when c.category = 'projects' then (array['active','planning','active','on_hold','completed'])[i.ordinality::integer]
        when c.category = 'activities' then (array['completed','scheduled','completed','scheduled','completed'])[i.ordinality::integer]
        when c.category in ('offers','advertisers','campaigns','tracking') then (array['active','active','draft','paused','active'])[i.ordinality::integer]
        when c.category = 'applications' then (array['approved','under_review','submitted','changes_required','draft'])[i.ordinality::integer]
        when c.category = 'content' then (array['published_demo','review','draft','scheduled','idea'])[i.ordinality::integer]
        when c.category = 'clicks' then 'synthetic'
        when c.category = 'conversions' then (array['approved_demo','approved_demo','pending_demo','rejected_demo','pending_demo'])[i.ordinality::integer]
        when c.category = 'commissions' then (array['approved_demo','pending_demo','reversed_demo','approved_demo','pending_demo'])[i.ordinality::integer]
        when c.category = 'payouts' then (array['forecast_only','not_payable','forecast_only','not_payable','not_payable'])[i.ordinality::integer]
        else 'demo'
      end,
      case
        when c.category = 'clicks' and i.ordinality = 1 then '100 синтетических переходов в демонстрационном источнике'
        when c.category = 'conversions' and i.ordinality = 1 then '12 модельных конверсий; общая условная ценность 18 000 RUB'
        when c.category = 'commissions' and i.ordinality = 1 then 'Условная комиссия 4 500 RUB; не финансовая проводка'
        when c.category = 'campaigns' and i.ordinality = 1 then 'Модельный бюджет 1 500 RUB; не расход и не списание'
        when c.category = 'payouts' then 'Только демонстрационный прогноз; платёжные операции отключены'
        else c.category || ' · демонстрационная запись для проверки связей и интерфейса'
      end,
      case
        when c.category = 'opportunities' and i.ordinality = 1 then jsonb_build_object('amount',90000,'currency','RUB','probability',70,'is_demo',true)
        when c.category = 'campaigns' and i.ordinality = 1 then jsonb_build_object('budget',1500,'currency','RUB','is_demo',true)
        when c.category = 'clicks' and i.ordinality = 1 then jsonb_build_object('event_count',100,'is_demo',true)
        when c.category = 'conversions' and i.ordinality = 1 then jsonb_build_object('conversion_count',12,'amount',18000,'currency','RUB','is_demo',true)
        when c.category = 'commissions' and i.ordinality = 1 then jsonb_build_object('amount',4500,'currency','RUB','is_demo',true)
        when c.category = 'payouts' and i.ordinality = 1 then jsonb_build_object('amount',4500,'currency','RUB','payable',false,'is_demo',true)
        else jsonb_build_object('is_demo',true)
      end,
      case
        when c.category = 'contacts' and i.ordinality = 1 then jsonb_build_object('account','accounts-01')
        when c.category = 'leads' and i.ordinality = 1 then jsonb_build_object('account','accounts-01','contact','contacts-01')
        when c.category = 'opportunities' and i.ordinality = 1 then jsonb_build_object('account','accounts-01','contact','contacts-01','lead','leads-01')
        when c.category = 'tasks' and i.ordinality = 1 then jsonb_build_object('opportunity','opportunities-01','project','projects-01')
        when c.category = 'projects' and i.ordinality = 1 then jsonb_build_object('opportunity','opportunities-01','account','accounts-01')
        when c.category = 'activities' and i.ordinality = 1 then jsonb_build_object('account','accounts-01','contact','contacts-01','opportunity','opportunities-01')
        when c.category = 'campaigns' and i.ordinality = 1 then jsonb_build_object('advertiser','advertisers-01','offer','offers-01')
        when c.category = 'tracking' and i.ordinality = 1 then jsonb_build_object('campaign','campaigns-01','offer','offers-01')
        when c.category = 'content' and i.ordinality = 1 then jsonb_build_object('offer','offers-01','campaign','campaigns-01')
        when c.category = 'clicks' and i.ordinality = 1 then jsonb_build_object('tracking','tracking-01','campaign','campaigns-01')
        when c.category = 'conversions' and i.ordinality = 1 then jsonb_build_object('click','clicks-01','tracking','tracking-01')
        when c.category = 'commissions' and i.ordinality = 1 then jsonb_build_object('conversion','conversions-01','offer','offers-01')
        when c.category = 'payouts' and i.ordinality = 1 then jsonb_build_object('commission','commissions-01')
        else '{}'::jsonb
      end,
      ((select count(*) from (select unnest(array[
        'accounts','contacts','leads','opportunities','tasks','projects','activities',
        'offers','advertisers','campaigns','tracking','applications','content',
        'clicks','conversions','commissions','payouts'
      ]) as category_name) categories where categories.category_name < c.category) * 5 + i.ordinality)::integer
    from (
      values
        ('accounts','CRM · Компании',array['ООО Северный Маяк','Вектор Плюс','Орбита Диджитал','Мастерская Потока','Альфа Контент']),
        ('contacts','CRM · Контакты',array['Анна Смирнова · директор по маркетингу','Илья Волков · основатель','Мария Орлова · руководитель продаж','Денис Крылов · операционный директор','Елена Морозова · performance lead']),
        ('leads','Продажи · Лиды',array['Запрос на performance-маркетинг','Автоматизация CRM','SEO-сопровождение','Контентная система','Монетизация трафика']),
        ('opportunities','Продажи · Сделки',array['Пилот KAPAY Revenue OS · 90 000 RUB','Внедрение CRM · 60 000 RUB','SEO-контракт · 45 000 RUB','Контент-производство · 35 000 RUB','Affiliate-партнёрство · 25 000 RUB']),
        ('tasks','Операции · Задачи',array['Проверить UTM и события','Согласовать медиаплан','Подготовить отчёт','Проверить интеграцию','Обновить каталог офферов']),
        ('projects','Операции · Проекты',array['Пилот Revenue OS','CRM для отдела продаж','SEO-рост сайта','Content Factory MVP','Affiliate-пилот']),
        ('activities','Операции · Активности',array['Демонстрация системы','Отправка предложения','Вводный звонок','Письмо партнёру','Разбор результатов']),
        ('offers','Монетизация · Офферы',array['SaaS · пробный период','Аудит рекламы','Настройка аналитики','SEO-спринт','Автоматизация процессов']),
        ('advertisers','Монетизация · Рекламодатели',array['Demo SaaS Advertiser','Demo Market Two','Demo AdTech Three','Demo Media Four','Demo Retail Five']),
        ('campaigns','Монетизация · Кампании',array['SaaS Trial Acquisition · 1 500 RUB','Поиск · бренд','Ретаргетинг · demo','Контент · обзор','Партнёрская воронка']),
        ('tracking','Монетизация · Tracking-ссылки',array['KAPAY demo tracking · search','demo-social-02','demo-email-03','demo-video-04','demo-partner-05']),
        ('applications','Монетизация · Партнёрские заявки',array['Demo Network Alpha','Demo Program Beta','Demo Network Gamma','Demo Program Delta','Demo Network Epsilon']),
        ('content','Монетизация · Affiliate-контент',array['Обзор SaaS-инструмента · demo','Сравнение платформ B/C','Лендинг автоматизации','Пост о кейсе','Видео-инструкция']),
        ('clicks','Аналитика · Клики',array['Search · 100 синтетических кликов','Social · synthetic','Email · synthetic','Video · synthetic','Partner · synthetic']),
        ('conversions','Аналитика · Конверсии',array['12 конверсий · 18 000 RUB · demo','Регистрация · demo','Покупка · demo','Лид · demo','Заказ · demo']),
        ('commissions','Финансы · Комиссии',array['Потенциальная комиссия · 4 500 RUB · demo','Комиссия · demo 02','Комиссия · demo 03','Комиссия · demo 04','Комиссия · demo 05']),
        ('payouts','Финансы · Выплаты',array['Прогноз · 4 500 RUB · не выплачивается','Выплата · demo 02','Выплата · demo 03','Выплата · demo 04','Выплата · demo 05'])
    ) as c(category, category_title, items)
    cross join lateral unnest(c.items) with ordinality as i(title, ordinality)
    on conflict (workspace_id, record_key) do nothing;
  end if;

  return v_workspace_id;
end;
$function$;

revoke all on function private.seed_demo_workspace(uuid) from public, anon, authenticated;

create or replace function public.restore_demo_workspace()
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_owner_id uuid := auth.uid();
begin
  if v_owner_id is null then
    raise exception 'authentication_required';
  end if;
  return private.seed_demo_workspace(v_owner_id);
end;
$function$;

revoke all on function public.restore_demo_workspace() from public, anon;
grant execute on function public.restore_demo_workspace() to authenticated;

create or replace function private.handle_auth_user_demo_seed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  perform private.seed_demo_workspace(new.id);
  return new;
end;
$function$;

revoke all on function private.handle_auth_user_demo_seed() from public, anon, authenticated;

drop trigger if exists on_auth_user_created_seed_demo on auth.users;
create trigger on_auth_user_created_seed_demo
  after insert on auth.users
  for each row execute function private.handle_auth_user_demo_seed();
