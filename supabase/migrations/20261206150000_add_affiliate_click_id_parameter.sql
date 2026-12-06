-- DIR-06: allow network-specific sub-ID parameters to carry internal click IDs.
alter table public.affiliate_tracking_links
  add column if not exists click_id_parameter text;

alter table public.affiliate_tracking_links
  add constraint affiliate_tracking_links_click_id_parameter_format
  check (
    click_id_parameter is null
    or click_id_parameter ~ '^[A-Za-z0-9_.-]{1,40}$'
  );

create unique index if not exists affiliate_clicks_click_ref_uidx
  on public.affiliate_clicks (click_ref);
