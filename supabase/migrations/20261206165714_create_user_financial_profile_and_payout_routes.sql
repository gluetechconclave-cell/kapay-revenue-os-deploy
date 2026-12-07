create table if not exists public.user_financial_profiles (
 id uuid primary key default gen_random_uuid(), user_id uuid not null unique references auth.users(id) on delete cascade,
 legal_name text, tax_residence_country char(2) not null default 'RU', tax_residence_basis text, operating_country char(2),
 legal_registration_country char(2), audience_countries text[] not null default '{}', business_type text, website text,
 residency_days_current_year integer check (residency_days_current_year is null or residency_days_current_year between 0 and 366),
 tax_profile_status text not null default 'owner_unconfirmed' check (tax_profile_status in ('owner_unconfirmed','owner_attested','document_reviewed','professional_reviewed')),
 tax_profile_verified_at timestamptz, profile_notes text, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.user_financial_instruments (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
 profile_id uuid not null references public.user_financial_profiles(id) on delete cascade, institution text not null,
 instrument_type text not null check (instrument_type in ('bank_account','debit_card','credit_card','payment_wallet','payment_provider','other')),
 country char(2) not null, currency char(3), payout_rails text[] not null default '{}', receives_international boolean,
 account_holder_matches boolean, verification_status text not null default 'unverified' check (verification_status in ('unverified','owner_attested','provider_confirmed')),
 verified_at timestamptz, evidence_reference text, notes text, is_active boolean not null default true,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists user_financial_instruments_user_id_idx on public.user_financial_instruments(user_id);
create index if not exists user_financial_instruments_profile_id_idx on public.user_financial_instruments(profile_id);
create table if not exists public.user_tax_scenarios (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade, country char(2) not null,
 legal_basis text, expected_days_per_year integer check (expected_days_per_year is null or expected_days_per_year between 0 and 366),
 tax_regime text, foreign_income_treatment text, treaty_and_reporting_notes text,
 estimated_effective_rate numeric(7,4) check (estimated_effective_rate is null or estimated_effective_rate between 0 and 100),
 professional_reviewed boolean not null default false,
 status text not null default 'research' check (status in ('research','eligible_to_assess','professional_reviewed','rejected')),
 source_url text, notes text, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists user_tax_scenarios_user_id_idx on public.user_tax_scenarios(user_id);
create table if not exists public.affiliate_payout_routes (
 id uuid primary key default gen_random_uuid(), direction_id uuid not null references public.directions(id) on delete cascade,
 network_name text not null, program_name text, payout_method text not null, supported_bank_countries text[] not null default '{}',
 tax_residency_scope text, currencies text[] not null default '{}', fee_summary text,
 eligibility_status text not null default 'needs_confirmation' check (eligibility_status in ('documented','conditional','needs_confirmation','unavailable')),
 restrictions text, source_url text, checked_at date, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists affiliate_payout_routes_direction_id_idx on public.affiliate_payout_routes(direction_id);
alter table public.user_financial_profiles enable row level security;
alter table public.user_financial_instruments enable row level security;
alter table public.user_tax_scenarios enable row level security;
alter table public.affiliate_payout_routes enable row level security;
revoke all on public.user_financial_profiles, public.user_financial_instruments, public.user_tax_scenarios, public.affiliate_payout_routes from anon;
grant select,insert,update,delete on public.user_financial_profiles, public.user_financial_instruments, public.user_tax_scenarios, public.affiliate_payout_routes to authenticated;
create policy "Users manage own financial profile" on public.user_financial_profiles for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "Users manage own financial instruments" on public.user_financial_instruments for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id and exists(select 1 from public.user_financial_profiles p where p.id = profile_id and p.user_id = (select auth.uid())));
create policy "Users manage own tax scenarios" on public.user_tax_scenarios for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "DIR06 members read payout routes" on public.affiliate_payout_routes for select to authenticated using (private.has_direction_access(direction_id));
create policy "DIR06 editors manage payout routes" on public.affiliate_payout_routes for all to authenticated using (private.can_edit_direction(direction_id)) with check (private.can_edit_direction(direction_id));
insert into public.affiliate_payout_routes (direction_id,network_name,payout_method,supported_bank_countries,tax_residency_scope,currencies,fee_summary,eligibility_status,restrictions,source_url,checked_at)
select d.id,'PartnerStack','PayPal / Stripe / Airwallex local bank transfer',
array['AR','AU','AT','AZ','BD','BE','BO','BW','BR','BG','CA','CL','CO','HR','CY','CZ','DK','EG','EE','FI','FR','GM','DE','GR','HK','HU','IN','ID','IE','IL','IT','JP','KE','LS','LI','LT','LU','MG','MW','MY','MT','MX','MA','NP','NL','NZ','NG','PK','PY','PE','PH','PL','PT','RW','SG','SK','SI','ZA','KR','ES','LK','SE','CH','TH','TR','UA','AE','GB','US','UY','VN','ZM'],
'Provider country coverage is distinct from partner/tax eligibility.',array['USD','EUR','GBP'],
'PayPal/Stripe fees vary; Airwallex fees depend on bank country and payout size.','conditional',
'Airwallex list does not include RU. This does not prove a Russian tax resident with a foreign bank account is eligible; confirm tax profile, account holder, sanctions screening and provider acceptance.',
'https://support.partnerstack.com/hc/en-us/articles/360009377934-Configuring-payout-providers',current_date
from public.directions d where d.code='DIR-06' and not exists(select 1 from public.affiliate_payout_routes x where x.direction_id=d.id and x.network_name='PartnerStack');
insert into public.affiliate_payout_routes (direction_id,network_name,payout_method,supported_bank_countries,tax_residency_scope,currencies,fee_summary,eligibility_status,restrictions,source_url,checked_at)
select d.id,'Awin','SEPA / BACS / ACH / domestic transfer / Payoneer international',
array['SEPA region','GB','US','NO','SE','DK','PL','CH','MX','BR','AU','CA'],
'Tax residency must be accepted by Awin; non-EU residents generally contract under AWIN LTD terms.',
array['EUR','GBP','USD','NOK','SEK','DKK','PLN','CHF','MXN','BRL','AUD','CAD'],
'Depends on country, currency and payment rail; Payoneer fees may apply.','conditional',
'Awin says service may be unavailable if tax-residency country is not offered. Awin has reported stopping payments to publishers located in Russia/Belarus due to bank sanctions; exact case must be confirmed.',
'https://success.awin.com/articles/en_US/Knowledge/what-are-the-available-payment-methods',current_date
from public.directions d where d.code='DIR-06' and not exists(select 1 from public.affiliate_payout_routes x where x.direction_id=d.id and x.network_name='Awin');
insert into public.affiliate_payout_routes (direction_id,network_name,payout_method,supported_bank_countries,tax_residency_scope,currencies,fee_summary,eligibility_status,restrictions,source_url,checked_at)
select d.id,'impact.com','Bank transfer / supported payment provider — confirm in partner account','{}',
'Country-specific tax onboarding and payout provider eligibility not yet verified.',array['USD','EUR','GBP'],
'Not verified; check current payment profile before applying.','needs_confirmation',
'No country or tax eligibility is assumed. Confirm account holder, tax forms, payout country and sanctions restrictions directly with impact.com.',
'https://impact.com/',current_date
from public.directions d where d.code='DIR-06' and not exists(select 1 from public.affiliate_payout_routes x where x.direction_id=d.id and x.network_name='impact.com');
