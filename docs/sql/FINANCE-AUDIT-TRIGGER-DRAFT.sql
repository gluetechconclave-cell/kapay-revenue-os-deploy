-- KAPAY Revenue OS — affiliate finance audit trigger (REVIEW DRAFT ONLY)
-- Not in supabase/migrations/. Do not apply to Production.
-- Prerequisites: validate on disposable Supabase; workspace migration must define
-- the intended audit visibility model before enabling any tenant-facing UI.
--
-- Reuses public.audit_log. Current live contract observed read-only:
--   RLS enabled; authenticated SELECT policy is admin-only.
--   No triggers currently capture affiliate_commissions / affiliate_payouts changes.
--   Existing table includes direction_id, actor_id, entity_table, entity_id,
--   action, changed_at, metadata. id is GENERATED ALWAYS AS IDENTITY.
--   relforcerowsecurity = false.
--
-- This first iteration is intentionally admin-only. It does NOT add workspace
-- visibility. Do not create a user-facing audit UI until audit_log is tenant-scoped.

create or replace function private.capture_affiliate_finance_audit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_old jsonb;
  v_new jsonb;
  v_row jsonb;
  v_entity_id uuid;
  v_direction_id uuid;
  v_actor_id uuid;
  v_field text;
  v_changed_fields jsonb := '{}'::jsonb;
  v_fields text[];
  v_action text;
begin
  if tg_op <> 'INSERT' then
    v_old := to_jsonb(old);
  end if;
  if tg_op <> 'DELETE' then
    v_new := to_jsonb(new);
  end if;

  v_row := case when tg_op = 'DELETE' then v_old else v_new end;
  v_entity_id := (v_row ->> 'id')::uuid;
  v_direction_id := (v_row ->> 'direction_id')::uuid;
  v_actor_id := (select auth.uid());

  if tg_table_name = 'affiliate_commissions' then
    v_fields := array['status', 'amount', 'currency', 'expected_payout_at', 'paid_at', 'payout_id'];
  elsif tg_table_name = 'affiliate_payouts' then
    v_fields := array['status', 'amount', 'currency', 'requested_at', 'paid_at'];
  else
    raise exception 'unsupported_finance_audit_table: %', tg_table_name;
  end if;

  foreach v_field in array v_fields loop
    if (v_old -> v_field) is distinct from (v_new -> v_field) then
      v_changed_fields := v_changed_fields || pg_catalog.jsonb_build_object(
        v_field,
        pg_catalog.jsonb_build_object(
          'before', v_old -> v_field,
          'after', v_new -> v_field
        )
      );
    end if;
  end loop;

  if tg_op = 'UPDATE' and v_changed_fields = '{}'::jsonb then
    return new;
  end if;

  if tg_op = 'INSERT' then
    v_action := 'created';
  elsif tg_op = 'DELETE' then
    v_action := 'deleted';
  elsif v_changed_fields ? 'status' then
    v_action := 'status_changed';
  else
    v_action := 'financial_fields_changed';
  end if;

  insert into public.audit_log (
    direction_id,
    actor_id,
    entity_table,
    entity_id,
    action,
    changed_at,
    metadata
  )
  values (
    v_direction_id,
    v_actor_id,
    tg_table_name,
    v_entity_id,
    v_action,
    pg_catalog.now(),
    pg_catalog.jsonb_build_object(
      'schema_version', 1,
      'source', 'database_trigger',
      'changed_fields', v_changed_fields
    )
  );

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$function$;

-- Keep the trigger function unavailable as a direct RPC to browser roles.
revoke all on function private.capture_affiliate_finance_audit()
  from public, anon, authenticated;

drop trigger if exists affiliate_commissions_finance_audit on public.affiliate_commissions;
create trigger affiliate_commissions_finance_audit
  after insert or update or delete on public.affiliate_commissions
  for each row execute function private.capture_affiliate_finance_audit();

drop trigger if exists affiliate_payouts_finance_audit on public.affiliate_payouts;
create trigger affiliate_payouts_finance_audit
  after insert or update or delete on public.affiliate_payouts
  for each row execute function private.capture_affiliate_finance_audit();

-- No grants or policies are added to public.audit_log here.
-- Its existing admin-only SELECT policy is deliberately preserved.
-- Before applying, test trigger-owner privileges, auth.uid() behavior for
-- authenticated and service-role writes, INSERT/UPDATE/DELETE capture,
-- no-op UPDATE suppression, rollback behavior, and audit row visibility.
