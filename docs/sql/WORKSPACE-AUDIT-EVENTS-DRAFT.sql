-- KAPAY Revenue OS — workspace-scoped audit event read model.
-- REVIEW DRAFT ONLY. Deliberately outside supabase/migrations/.
-- Keep public.audit_log as the platform/admin-only audit ledger.
-- This table is a separate, redacted workspace feed; it is not a copy of raw audit_log.

create table if not exists public.workspace_audit_events (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete restrict,
  actor_user_id uuid references auth.users(id) on delete set null,
  subject_user_id uuid references auth.users(id) on delete set null,
  event_domain text not null check (event_domain in ('operations', 'finance', 'security')),
  event_type text not null check (event_type in ('account.created', 'account.updated', 'contact.created', 'contact.updated', 'lead.created', 'lead.updated', 'opportunity.created', 'opportunity.updated', 'task.created', 'task.updated', 'activity.created', 'activity.updated', 'delivery_project.created', 'delivery_project.updated', 'touchpoint.created', 'affiliate_campaign.created', 'affiliate_campaign.updated', 'affiliate_conversion.recorded', 'commission.status_changed', 'payout.status_changed', 'expense.status_changed', 'member.invited', 'member.invitation_revoked', 'member.activated', 'member.role_changed', 'member.suspended', 'member.reactivated', 'data.exported')),
  entity_table text not null check (length(btrim(entity_table)) between 1 and 80),
  entity_id uuid,
  status_before text,
  status_after text,
  role_before text,
  role_after text,
  amount_before numeric(14,2),
  amount_after numeric(14,2),
  currency text check (currency is null or currency ~ '^[A-Z]{3}$'),
  request_id uuid,
  created_at timestamptz not null default now()
);

create index if not exists workspace_audit_events_scope_time_idx
  on public.workspace_audit_events(workspace_id, created_at desc, id desc);
create index if not exists workspace_audit_events_scope_domain_time_idx
  on public.workspace_audit_events(workspace_id, event_domain, created_at desc);

alter table public.workspace_audit_events enable row level security;
alter table public.workspace_audit_events force row level security;

revoke all on public.workspace_audit_events from public, anon, authenticated;
grant select on public.workspace_audit_events to authenticated;

create or replace function private.can_read_workspace_audit(
  p_workspace_id uuid,
  p_event_domain text
)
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
      and (
        wm.role in ('owner', 'admin')
        or (p_event_domain = 'operations' and wm.role in ('manager', 'analyst'))
        or (p_event_domain = 'finance' and wm.role = 'finance_viewer')
      )
  );
$function$;

revoke all on function private.can_read_workspace_audit(uuid, text)
  from public, anon;
grant execute on function private.can_read_workspace_audit(uuid, text)
  to authenticated;

drop policy if exists workspace_audit_events_read_scoped
  on public.workspace_audit_events;
create policy workspace_audit_events_read_scoped
  on public.workspace_audit_events
  for select to authenticated
  using (
    (select private.can_read_workspace_audit(workspace_id, event_domain))
  );

-- No INSERT/UPDATE/DELETE policy and no write grants for browser roles.
-- Only reviewed SECURITY DEFINER database triggers/RPCs owned by a trusted
-- database role may append events. No raw before/after JSON or free-form notes
-- are stored in this workspace-facing feed.
