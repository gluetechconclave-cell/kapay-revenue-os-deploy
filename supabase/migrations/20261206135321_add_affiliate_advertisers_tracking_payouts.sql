
create table if not exists public.affiliate_advertisers (
 id uuid primary key default gen_random_uuid(),
 direction_id uuid not null references public.directions(id) on delete restrict,
 name text not null,
 website text,
 country text,
 industry text,
 contact_name text,
 contact_email text,
 status text not null default 'research' check(status in ('research','contacted','approved','active','paused','blocked')),
 source_url text,
 notes text,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.affiliate_tracking_links (
 id uuid primary key default gen_random_uuid(),
 direction_id uuid not null references public.directions(id) on delete restrict,
 campaign_id uuid references public.affiliate_campaigns(id) on delete set null,
 offer_id uuid references public.affiliate_offers(id) on delete set null,
 label text not null,
 tracking_id text not null unique,
 destination_url text not null,
 tracking_url text,
 channel text,
 source text,
 medium text,
 campaign text,
 content text,
 term text,
 status text not null default 'draft' check(status in ('draft','active','paused','expired')),
 verified_at timestamptz,
 notes text,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.affiliate_payouts (
 id uuid primary key default gen_random_uuid(),
 direction_id uuid not null references public.directions(id) on delete restrict,
 network_id uuid references public.affiliate_networks(id) on delete set null,
 payout_reference text,
 amount numeric(14,2) not null default 0 check(amount >= 0),
 currency char(3) not null default 'USD',
 payment_method text,
 status text not null default 'pending' check(status in ('pending','processing','paid','failed','cancelled')),
 requested_at timestamptz,
 paid_at timestamptz,
 notes text,
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
alter table public.affiliate_programs add column if not exists advertiser_id uuid references public.affiliate_advertisers(id) on delete set null;
alter table public.affiliate_commissions add column if not exists payout_id uuid references public.affiliate_payouts(id) on delete set null;

create index if not exists affiliate_advertisers_direction_status_idx on public.affiliate_advertisers(direction_id,status);
create index if not exists affiliate_tracking_links_campaign_idx on public.affiliate_tracking_links(campaign_id,status);
create index if not exists affiliate_tracking_links_offer_idx on public.affiliate_tracking_links(offer_id);
create index if not exists affiliate_payouts_direction_status_idx on public.affiliate_payouts(direction_id,status,currency);

do $$
declare t text;
begin
 foreach t in array array['affiliate_advertisers','affiliate_tracking_links','affiliate_payouts']
 loop
  execute format('alter table public.%I enable row level security',t);
  execute format('grant select, insert, update, delete on public.%I to authenticated',t);
  execute format('create policy %I on public.%I for select to authenticated using ((select private.has_direction_access(direction_id)))',t||'_read_direction',t);
  execute format('create policy %I on public.%I for insert to authenticated with check ((select private.can_edit_direction(direction_id)))',t||'_insert_direction',t);
  execute format('create policy %I on public.%I for update to authenticated using ((select private.can_edit_direction(direction_id))) with check ((select private.can_edit_direction(direction_id)))',t||'_update_direction',t);
  execute format('create policy %I on public.%I for delete to authenticated using ((select private.can_edit_direction(direction_id)))',t||'_delete_direction',t);
 end loop;
end $$;
