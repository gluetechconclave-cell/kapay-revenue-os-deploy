-- PROPOSAL ONLY — NOT APPLIED TO SUPABASE.
-- Review and approve before moving this into supabase/migrations/ and applying.
-- Tables are intentionally isolated from public client access. Edge Functions use server-side secret keys.

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  order_no text not null unique,
  product_code text not null,
  product_version text not null default '0.1',
  customer_name text not null,
  customer_email text not null,
  amount_minor bigint not null check (amount_minor > 0),
  currency char(3) not null default 'RUB' check (currency = 'RUB'),
  status text not null default 'pending'
    check (status in ('pending','paid','canceled','refunded','fulfillment_pending','fulfilled','fulfillment_failed')),
  provider text not null default 'yookassa' check (provider in ('yookassa')),
  provider_payment_id text unique,
  idempotency_key uuid not null unique,
  confirmation_url text,
  paid_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.payment_events (
  id uuid primary key default gen_random_uuid(),
  provider text not null,
  provider_payment_id text not null,
  event_type text not null,
  payload_hash text not null,
  processing_status text not null default 'received'
    check (processing_status in ('received','processed','duplicate','rejected','failed')),
  received_at timestamptz not null default now(),
  processed_at timestamptz,
  unique (provider, provider_payment_id, event_type)
);

create table if not exists public.deliveries (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders(id) on delete restrict,
  storage_path text not null,
  status text not null default 'pending'
    check (status in ('pending','ready','delivered','expired','revoked','failed')),
  access_token_hash text,
  access_expires_at timestamptz,
  attempt_count integer not null default 0 check (attempt_count >= 0),
  delivered_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists orders_status_created_idx
  on public.orders(status, created_at desc);
create index if not exists payment_events_payment_idx
  on public.payment_events(provider_payment_id, received_at desc);
create index if not exists deliveries_status_idx
  on public.deliveries(status, created_at desc);

alter table public.orders enable row level security;
alter table public.payment_events enable row level security;
alter table public.deliveries enable row level security;

revoke all on public.orders from anon, authenticated;
revoke all on public.payment_events from anon, authenticated;
revoke all on public.deliveries from anon, authenticated;

grant all on public.orders to service_role;
grant all on public.payment_events to service_role;
grant all on public.deliveries to service_role;

-- No public/authenticated policies are intentionally defined.
-- A later reviewed RPC should atomically:
-- 1) insert payment_events (ON CONFLICT => duplicate),
-- 2) lock the matching order,
-- 3) verify provider_payment_id, amount_minor and currency,
-- 4) transition pending -> paid once,
-- 5) create exactly one deliveries row.
-- Webhook handler must GET the payment from YooKassa before calling that RPC.
