-- The existing click_ref unique constraint already provides the required unique index.
drop index if exists public.affiliate_clicks_click_ref_uidx;
