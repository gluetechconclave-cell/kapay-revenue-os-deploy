create table if not exists public.user_affiliate_payout_profiles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  direction_id uuid not null references public.directions(id) on delete cascade,
  network_id uuid references public.affiliate_networks(id) on delete set null,
  program_id uuid references public.affiliate_programs(id) on delete set null,
  partner_name text not null,
  payout_method text,
  instrument_id uuid references public.user_financial_instruments(id) on delete set null,
  instrument_label text,
  payout_currency text,
  minimum_threshold numeric(14,2),
  fee_summary text,
  eligibility_status text not null default 'not_configured'
    check (eligibility_status in ('not_configured','draft','owner_attested','provider_confirmed','conditional','unavailable','paused')),
  provider_confirmation_date date,
  source_url text,
  last_checked_at date,
  is_primary boolean not null default false,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint user_affiliate_payout_profiles_partner_scope
    check (network_id is not null or program_id is not null or length(trim(partner_name)) > 0)
);
create index if not exists user_affiliate_payout_profiles_user_idx on public.user_affiliate_payout_profiles(user_id);
create index if not exists user_affiliate_payout_profiles_program_idx on public.user_affiliate_payout_profiles(program_id);
create index if not exists user_affiliate_payout_profiles_instrument_idx on public.user_affiliate_payout_profiles(instrument_id);
alter table public.user_affiliate_payout_profiles enable row level security;
revoke all on public.user_affiliate_payout_profiles from anon;
grant select, insert, update, delete on public.user_affiliate_payout_profiles to authenticated;
create policy "Users manage their own affiliate payout profiles"
  on public.user_affiliate_payout_profiles for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
