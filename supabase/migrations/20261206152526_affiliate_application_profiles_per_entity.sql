
alter table public.affiliate_applications
  add column if not exists business_name text,
  add column if not exists business_website text,
  add column if not exists linkedin_url text,
  add column if not exists business_location_country text,
  add column if not exists business_registration_country text,
  add column if not exists business_description text,
  add column if not exists business_type text,
  add column if not exists industries text,
  add column if not exists promotion_channels text,
  add column if not exists customer_types text,
  add column if not exists preferred_commission_structure text,
  add column if not exists tax_residence_country text,
  add column if not exists audience_countries text,
  add column if not exists audience_monthly_size bigint,
  add column if not exists audience_size_metric text,
  add column if not exists audience_monthly_size_source text,
  add column if not exists monthly_website_sessions bigint,
  add column if not exists monthly_website_sessions_source text,
  add column if not exists audience_verified_at timestamptz;

comment on column public.affiliate_applications.business_location_country is 'Country where the business/operator is based; separate from tax residence and legal registration.';
comment on column public.affiliate_applications.business_registration_country is 'Country of legal entity registration; blank when no legal entity is confirmed.';
comment on column public.affiliate_applications.tax_residence_country is 'Owner-confirmed tax residence; do not infer from physical location.';
comment on column public.affiliate_applications.audience_monthly_size is 'Owner-confirmed or source-verified monthly audience size; null until evidenced.';
comment on column public.affiliate_applications.audience_monthly_size_source is 'Evidence URL or source description for monthly audience size.';
comment on column public.affiliate_applications.monthly_website_sessions is 'Monthly website sessions from analytics; null until measured.';
comment on column public.affiliate_applications.monthly_website_sessions_source is 'Evidence source for website sessions, e.g. GA4 property and reporting period.';
