-- Replace partial index with a full unique index so PostgREST ON CONFLICT can infer it.
drop index if exists public.affiliate_commissions_conversion_uidx;
create unique index if not exists affiliate_commissions_conversion_uidx
  on public.affiliate_commissions (conversion_id);
