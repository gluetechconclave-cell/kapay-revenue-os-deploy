drop policy if exists "Users manage their own affiliate payout profiles"
  on public.user_affiliate_payout_profiles;
create policy "Users manage their own affiliate payout profiles"
  on public.user_affiliate_payout_profiles for all to authenticated
  using ((select auth.uid()) = user_id)
  with check (
    (select auth.uid()) = user_id
    and (
      instrument_id is null
      or exists (
        select 1 from public.user_financial_instruments i
        where i.id = instrument_id and i.user_id = (select auth.uid())
      )
    )
  );
