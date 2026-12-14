
insert into public.directions (code,name,description,sort_order,is_active)
values ('DIR-06','Партнёрская монетизация трафика','Affiliate Revenue Engine: партнёрские сети, программы, офферы, кампании, tracking, комиссии, расходы, контент и аналитика.',6,true)
on conflict (code) do update set name=excluded.name, description=excluded.description, sort_order=excluded.sort_order, is_active=true;

create table if not exists public.affiliate_networks (
 id uuid primary key default gen_random_uuid(),
 direction_id uuid not null references public.directions(id) on delete restrict,
 name text not null,
 website text,
 contact_name text,
 contact_email text,
 geo_supported text[] not null default '{}',
 payment_terms text,
 payout_threshold numeric(14,2),
 payout_currency char(3) not null default 'USD',
 status text not null default 'research' check(status in ('research','applied','approved','active','paused','rejected')),
 notes text,
 source_url text,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.affiliate_programs (
 id uuid primary key default gen_random_uuid(),
 direction_id uuid not null references public.directions(id) on delete restrict,
 network_id uuid references public.affiliate_networks(id) on delete set null,
 advertiser_name text not null,
 program_name text not null,
 website text,
 geo_supported text[] not null default '{}',
 attribution_model text,
 cookie_days integer check(cookie_days is null or cookie_days >= 0),
 commission_type text not null default 'unknown' check(commission_type in ('cpa','cpl','revshare','recurring','hybrid','flat','unknown')),
 commission_value numeric(14,4),
 commission_currency char(3),
 payout_terms text,
 restrictions text,
 status text not null default 'research' check(status in ('research','applied','approved','active','paused','rejected','closed')),
 source_url text,
 verified_at timestamptz,
 evidence_notes text,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.affiliate_offers (
 id uuid primary key default gen_random_uuid(),
 direction_id uuid not null references public.directions(id) on delete restrict,
 program_id uuid references public.affiliate_programs(id) on delete set null,
 name text not null,
 category text,
 audience text,
 landing_url text,
 affiliate_url text,
 geo_supported text[] not null default '{}',
 commission_type text not null default 'unknown' check(commission_type in ('cpa','cpl','revshare','recurring','hybrid','flat','unknown')),
 commission_value numeric(14,4),
 commission_currency char(3),
 cookie_days integer check(cookie_days is null or cookie_days >= 0),
 demand_score integer check(demand_score between 0 and 20),
 commission_score integer check(commission_score between 0 and 15),
 conversion_score integer check(conversion_score between 0 and 15),
 quality_score integer check(quality_score between 0 and 15),
 geo_score integer check(geo_score between 0 and 10),
 ltv_score integer check(ltv_score between 0 and 10),
 payout_score integer check(payout_score between 0 and 5),
 competition_score integer check(competition_score between 0 and 5),
 channel_fit_score integer check(channel_fit_score between 0 and 5),
 score_total integer generated always as (
 coalesce(demand_score,0)+coalesce(commission_score,0)+coalesce(conversion_score,0)+coalesce(quality_score,0)+coalesce(geo_score,0)+coalesce(ltv_score,0)+coalesce(payout_score,0)+coalesce(competition_score,0)+coalesce(channel_fit_score,0)
 ) stored,
 score_evidence text,
 status text not null default 'research' check(status in ('research','approved','active','paused','rejected','archived')),
 verified_at timestamptz,
 source_url text,
 notes text,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.affiliate_campaigns (
 id uuid primary key default gen_random_uuid(),
 direction_id uuid not null references public.directions(id) on delete restrict,
 offer_id uuid references public.affiliate_offers(id) on delete set null,
 name text not null,
 channel text not null,
 source text,
 medium text,
 campaign_code text,
 landing_url text,
 tracking_template text,
 budget numeric(14,2) not null default 0 check(budget >= 0),
 budget_currency char(3) not null default 'USD',
 start_date date,
 end_date date,
 status text not null default 'draft' check(status in ('draft','planned','active','paused','completed','cancelled')),
 owner_id uuid references auth.users(id) on delete set null,
 notes text,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.affiliate_clicks (
 id uuid primary key default gen_random_uuid(),
 direction_id uuid not null references public.directions(id) on delete restrict,
 campaign_id uuid references public.affiliate_campaigns(id) on delete set null,
 offer_id uuid references public.affiliate_offers(id) on delete set null,
 click_ref text not null unique,
 clicked_at timestamptz not null default now(),
 source text,
 medium text,
 campaign text,
 content text,
 term text,
 country_code char(2),
 device_type text,
 landing_path text,
 referrer_host text,
 is_test boolean not null default false,
 created_at timestamptz not null default now()
);
create table if not exists public.affiliate_conversions (
 id uuid primary key default gen_random_uuid(),
 direction_id uuid not null references public.directions(id) on delete restrict,
 campaign_id uuid references public.affiliate_campaigns(id) on delete set null,
 offer_id uuid references public.affiliate_offers(id) on delete set null,
 click_id uuid references public.affiliate_clicks(id) on delete set null,
 external_conversion_id text,
 conversion_type text not null default 'sale' check(conversion_type in ('lead','sale','trial','subscription','other')),
 occurred_at timestamptz not null default now(),
 amount numeric(14,2),
 currency char(3),
 status text not null default 'pending' check(status in ('pending','approved','rejected','refunded')),
 source text,
 notes text,
 created_at timestamptz not null default now(),
 unique (offer_id, external_conversion_id)
);
create table if not exists public.affiliate_commissions (
 id uuid primary key default gen_random_uuid(),
 direction_id uuid not null references public.directions(id) on delete restrict,
 conversion_id uuid references public.affiliate_conversions(id) on delete set null,
 offer_id uuid references public.affiliate_offers(id) on delete set null,
 amount numeric(14,2) not null default 0 check(amount >= 0),
 currency char(3) not null default 'USD',
 status text not null default 'pending' check(status in ('pending','approved','rejected','paid','reversed')),
 expected_payout_at date,
 paid_at timestamptz,
 external_ref text,
 notes text,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.affiliate_expenses (
 id uuid primary key default gen_random_uuid(),
 direction_id uuid not null references public.directions(id) on delete restrict,
 campaign_id uuid references public.affiliate_campaigns(id) on delete set null,
 expense_type text not null,
 description text,
 amount numeric(14,2) not null check(amount >= 0),
 currency char(3) not null default 'USD',
 occurred_on date not null default current_date,
 status text not null default 'incurred' check(status in ('planned','incurred','refunded')),
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now()
);
create table if not exists public.affiliate_content (
 id uuid primary key default gen_random_uuid(),
 direction_id uuid not null references public.directions(id) on delete restrict,
 campaign_id uuid references public.affiliate_campaigns(id) on delete set null,
 offer_id uuid references public.affiliate_offers(id) on delete set null,
 title text not null,
 content_type text not null default 'article',
 channel text,
 target_keyword text,
 audience text,
 intent text,
 cta text,
 canonical_url text,
 disclosure_required boolean not null default true,
 disclosure_checked boolean not null default false,
 status text not null default 'idea' check(status in ('idea','brief','draft','review','scheduled','published','archived')),
 publish_at timestamptz,
 published_at timestamptz,
 notes text,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);

create index if not exists affiliate_programs_direction_status_idx on public.affiliate_programs(direction_id,status);
create index if not exists affiliate_offers_direction_status_score_idx on public.affiliate_offers(direction_id,status,score_total desc);
create index if not exists affiliate_campaigns_direction_status_idx on public.affiliate_campaigns(direction_id,status);
create index if not exists affiliate_clicks_campaign_date_idx on public.affiliate_clicks(campaign_id,clicked_at desc);
create index if not exists affiliate_conversions_offer_date_idx on public.affiliate_conversions(offer_id,occurred_at desc);
create index if not exists affiliate_commissions_status_currency_idx on public.affiliate_commissions(direction_id,status,currency);
create index if not exists affiliate_expenses_campaign_date_idx on public.affiliate_expenses(campaign_id,occurred_on desc);
create index if not exists affiliate_content_direction_status_idx on public.affiliate_content(direction_id,status);

do $$
declare t text;
begin
 foreach t in array array['affiliate_networks','affiliate_programs','affiliate_offers','affiliate_campaigns','affiliate_clicks','affiliate_conversions','affiliate_commissions','affiliate_expenses','affiliate_content']
 loop
  execute format('alter table public.%I enable row level security',t);
  execute format('grant select, insert, update, delete on public.%I to authenticated',t);
  execute format('create policy %I on public.%I for select to authenticated using ((select private.has_direction_access(direction_id)))',t||'_read_direction',t);
  execute format('create policy %I on public.%I for insert to authenticated with check ((select private.can_edit_direction(direction_id)))',t||'_insert_direction',t);
  execute format('create policy %I on public.%I for update to authenticated using ((select private.can_edit_direction(direction_id))) with check ((select private.can_edit_direction(direction_id)))',t||'_update_direction',t);
  execute format('create policy %I on public.%I for delete to authenticated using ((select private.can_edit_direction(direction_id)))',t||'_delete_direction',t);
 end loop;
end $$;
