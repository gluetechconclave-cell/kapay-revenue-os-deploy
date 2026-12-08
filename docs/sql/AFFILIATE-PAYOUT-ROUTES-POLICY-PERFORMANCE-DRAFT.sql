-- REVIEW-ONLY DRAFT — NOT APPLIED TO ANY SUPABASE ENVIRONMENT.
-- Purpose: remove the overlapping permissive SELECT path on
-- public.affiliate_payout_routes while preserving write authorization.
--
-- Production read-only inspection confirmed:
--   "DIR06 editors manage payout routes" FOR ALL
--       USING/WITH CHECK private.can_edit_direction(direction_id)
--   "DIR06 members read payout routes" FOR SELECT
--       USING private.has_direction_access(direction_id)
--
-- can_edit_direction() implies has_direction_access():
--   * admins satisfy both helpers; or
--   * non-admin editors must have a direction_memberships row,
--     and additionally hold direction_manager/specialist role.
-- Therefore removing SELECT from the FOR ALL policy does not reduce
-- the intended editor read set; the member SELECT policy still covers it.
--
-- Apply only as a reviewed migration after isolated contract tests and
-- explicit approval. Do not run manually in Production.

begin;

drop policy if exists "DIR06 editors manage payout routes"
  on public.affiliate_payout_routes;

create policy "DIR06 editors insert payout routes"
  on public.affiliate_payout_routes
  for insert to authenticated
  with check (private.can_edit_direction(direction_id));

create policy "DIR06 editors update payout routes"
  on public.affiliate_payout_routes
  for update to authenticated
  using (private.can_edit_direction(direction_id))
  with check (private.can_edit_direction(direction_id));

create policy "DIR06 editors delete payout routes"
  on public.affiliate_payout_routes
  for delete to authenticated
  using (private.can_edit_direction(direction_id));

-- Existing "DIR06 members read payout routes" SELECT policy is retained.
-- Verify effective SELECT access and INSERT/UPDATE/DELETE behavior using
-- admin, direction_manager, specialist, ordinary member, and non-member
-- identities before any rollout.

rollback;
