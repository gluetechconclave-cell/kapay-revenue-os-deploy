-- KAPAY DIR-06: structured registration and application pipeline.
-- Secrets, passwords, OTPs, tax IDs, bank details and identity documents are intentionally excluded.

create table if not exists public.affiliate_applications (
  id uuid primary key default gen_random_uuid(),
  direction_id uuid not null references public.directions(id) on delete restrict,
  network_id uuid references public.affiliate_networks(id) on delete restrict,
  program_id uuid references public.affiliate_programs(id) on delete restrict,
  status text not null default 'not_started'
    check (status in (
      'not_started',
      'draft',
      'owner_action_required',
      'submitted',
      'under_review',
      'approved',
      'rejected',
      'changes_required',
      'active',
      'paused'
    )),
  account_email text,
  signup_url text,
  dashboard_url text,
  application_id text,
  submitted_at timestamptz,
  decision_at timestamptz,
  last_checked_at timestamptz,
  next_action text,
  next_action_owner text
    check (next_action_owner is null or next_action_owner in ('owner','agent','provider')),
  next_check_at timestamptz,
  decision_reason text,
  evidence_url text,
  notes text,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint affiliate_applications_exactly_one_target
    check ((network_id is not null) <> (program_id is not null))
);

create index if not exists affiliate_applications_direction_status_idx
  on public.affiliate_applications(direction_id, status);
create index if not exists affiliate_applications_network_idx
  on public.affiliate_applications(network_id) where network_id is not null;
create index if not exists affiliate_applications_program_idx
  on public.affiliate_applications(program_id) where program_id is not null;
create index if not exists affiliate_applications_next_check_idx
  on public.affiliate_applications(next_check_at) where next_check_at is not null;

alter table public.affiliate_applications enable row level security;

revoke all on public.affiliate_applications from anon;
grant select, insert, update, delete on public.affiliate_applications to authenticated;

drop policy if exists affiliate_applications_read_direction on public.affiliate_applications;
create policy affiliate_applications_read_direction
  on public.affiliate_applications for select to authenticated
  using ((select private.has_direction_access(direction_id)));

drop policy if exists affiliate_applications_insert_direction on public.affiliate_applications;
create policy affiliate_applications_insert_direction
  on public.affiliate_applications for insert to authenticated
  with check ((select private.can_edit_direction(direction_id)));

drop policy if exists affiliate_applications_update_direction on public.affiliate_applications;
create policy affiliate_applications_update_direction
  on public.affiliate_applications for update to authenticated
  using ((select private.can_edit_direction(direction_id)))
  with check ((select private.can_edit_direction(direction_id)));

drop policy if exists affiliate_applications_delete_direction on public.affiliate_applications;
create policy affiliate_applications_delete_direction
  on public.affiliate_applications for delete to authenticated
  using ((select private.can_edit_direction(direction_id)));
