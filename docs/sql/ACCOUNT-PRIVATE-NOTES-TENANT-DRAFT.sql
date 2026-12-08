-- KAPAY Revenue OS — protected account notes relation (REVIEW DRAFT ONLY)
-- Keep outside supabase/migrations/. Never apply to Production without explicit approval.
-- Intended to run only after WORKSPACE-IDENTITY-CORE-DRAFT.sql and
-- CRM-TENANT-ADDITIVE-DRAFT.sql have been validated in an isolated database.
--
-- Safety contract:
--   * accounts.notes is restricted free-text data and must not be exposed to analysts
--     or finance_viewers through the general account directory.
--   * Copy first, verify exact values/workspace ownership, then clear the legacy field
--     in a separate, explicitly reviewed phase. This file does NOT clear accounts.notes.
--   * Workspace is derived from the parent account; clients cannot choose it.
--   * Only active owner/admin/manager/operator members can read or write private notes.
--   * All access is enforced by PostgreSQL privileges + RLS, not UI visibility.

begin;

do $preflight$
begin
  if to_regclass('public.accounts') is null then
    raise exception 'account_private_notes_missing_accounts';
  end if;
  if to_regclass('public.workspaces') is null
     or to_regclass('private.workspace_memberships') is null then
    raise exception 'account_private_notes_missing_workspace_identity';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='accounts'
      and column_name='workspace_id' and data_type='uuid'
  ) then
    raise exception 'account_private_notes_missing_accounts_workspace_id';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='accounts'
      and column_name='notes'
  ) then
    raise exception 'account_private_notes_missing_legacy_notes_column';
  end if;
  if not exists (
    select 1 from pg_class c
    join pg_index i on i.indexrelid=c.oid
    where c.oid='public.accounts_workspace_id_id_uidx'::regclass
      and i.indisunique and i.indisvalid
  ) then
    raise exception 'account_private_notes_missing_accounts_workspace_unique_key';
  end if;
  if exists (select 1 from public.accounts where workspace_id is null) then
    raise exception 'account_private_notes_accounts_workspace_backfill_incomplete';
  end if;
  if exists (
    select 1 from public.accounts a
    left join public.workspaces w on w.id=a.workspace_id
    where w.id is null
  ) then
    raise exception 'account_private_notes_accounts_workspace_reference_invalid';
  end if;
end
$preflight$;

create table if not exists public.account_private_notes (
  account_id uuid primary key,
  workspace_id uuid not null,
  notes text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Same-workspace parent binding. NOT VALID avoids silently accepting old bad rows;
-- this is a new table, so validation should succeed immediately after backfill.
do $fk$
begin
  if not exists (
    select 1 from pg_constraint
    where conname='account_private_notes_same_workspace_fk'
      and conrelid='public.account_private_notes'::regclass
  ) then
    alter table public.account_private_notes
      add constraint account_private_notes_same_workspace_fk
      foreign key (workspace_id, account_id)
      references public.accounts(workspace_id, id)
      on update restrict on delete restrict not valid;
  end if;
end
$fk$;

create or replace function private.can_view_account_private_notes(p_workspace_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (
    select 1
    from private.workspace_memberships wm
    where wm.workspace_id = p_workspace_id
      and wm.user_id = (select auth.uid())
      and wm.status = 'active'
      and wm.role in ('owner', 'admin', 'manager', 'operator')
  );
$function$;

revoke all on function private.can_view_account_private_notes(uuid) from public, anon;
grant execute on function private.can_view_account_private_notes(uuid) to authenticated;

alter table public.account_private_notes enable row level security;
alter table public.account_private_notes force row level security;

revoke all on public.account_private_notes from public, anon;
grant select, insert, update, delete on public.account_private_notes to authenticated;

drop policy if exists account_private_notes_select_authorized on public.account_private_notes;
create policy account_private_notes_select_authorized
  on public.account_private_notes for select to authenticated
  using ((select private.can_view_account_private_notes(workspace_id)));

drop policy if exists account_private_notes_insert_authorized on public.account_private_notes;
create policy account_private_notes_insert_authorized
  on public.account_private_notes for insert to authenticated
  with check ((select private.can_view_account_private_notes(workspace_id)));

drop policy if exists account_private_notes_update_authorized on public.account_private_notes;
create policy account_private_notes_update_authorized
  on public.account_private_notes for update to authenticated
  using ((select private.can_view_account_private_notes(workspace_id)))
  with check ((select private.can_view_account_private_notes(workspace_id)));

drop policy if exists account_private_notes_delete_authorized on public.account_private_notes;
create policy account_private_notes_delete_authorized
  on public.account_private_notes for delete to authenticated
  using ((select private.can_view_account_private_notes(workspace_id)));

comment on table public.account_private_notes is
  'Restricted account free-text notes. Active workspace owner/admin/manager/operator only; analysts and finance_viewers denied.';

-- Backfill is intentionally non-destructive and repeatable. Existing target rows
-- are never overwritten; a mismatch causes the verification block below to fail.
insert into public.account_private_notes(account_id, workspace_id, notes, created_at, updated_at)
select a.id, a.workspace_id, a.notes, coalesce(a.created_at, now()), coalesce(a.updated_at, now())
from public.accounts a
where a.notes is not null
on conflict (account_id) do nothing;

do $verify_backfill$
declare
  v_source_count bigint;
  v_target_count bigint;
  v_missing_count bigint;
  v_mismatch_count bigint;
begin
  select count(*) into v_source_count
  from public.accounts where notes is not null;

  select count(*) into v_target_count
  from public.account_private_notes;

  select count(*) into v_missing_count
  from public.accounts a
  left join public.account_private_notes n on n.account_id=a.id
  where a.notes is not null and n.account_id is null;

  select count(*) into v_mismatch_count
  from public.accounts a
  join public.account_private_notes n on n.account_id=a.id
  where a.notes is not null
    and (n.workspace_id is distinct from a.workspace_id
      or n.notes is distinct from a.notes);

  if v_source_count <> v_target_count
     or v_missing_count <> 0
     or v_mismatch_count <> 0 then
    raise exception 'account_private_notes_backfill_verification_failed:source=%,target=%,missing=%,mismatch=%',
      v_source_count, v_target_count, v_missing_count, v_mismatch_count;
  end if;
end
$verify_backfill$;

-- Verify the FK against the newly copied relation. This validates parent/workspace
-- equality without modifying source data.
alter table public.account_private_notes
  validate constraint account_private_notes_same_workspace_fk;

-- IMPORTANT: accounts.notes is deliberately NOT cleared in this draft.
-- After a separate backup/restore rehearsal and explicit review of the verified
-- counts/checksums, run the following as a separately approved migration step:
--
-- update public.accounts a
-- set notes = null
-- from public.account_private_notes n
-- where n.account_id = a.id
--   and n.workspace_id = a.workspace_id
--   and n.notes = a.notes
--   and a.notes is not null;
--
-- Then assert that no non-NULL legacy notes remain. Do not drop the legacy column
-- until application consumers, exports, views, RPCs and rollback are reviewed.

commit;
