create unique index if not exists user_affiliate_payout_profiles_program_unique
  on public.user_affiliate_payout_profiles(user_id, program_id)
  where program_id is not null;
create unique index if not exists user_affiliate_payout_profiles_network_unique
  on public.user_affiliate_payout_profiles(user_id, network_id)
  where program_id is null and network_id is not null;
