-- DIR-06 conversion postback idempotency.
create unique index if not exists affiliate_conversions_source_external_id_uidx
  on public.affiliate_conversions (source, external_conversion_id);

-- One commission row per conversion; NULL conversion_id rows remain unrestricted.
create unique index if not exists affiliate_commissions_conversion_uidx
  on public.affiliate_commissions (conversion_id);
