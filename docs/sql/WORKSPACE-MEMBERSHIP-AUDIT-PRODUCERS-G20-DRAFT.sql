-- G20 trusted workspace membership audit producers — REVIEW DRAFT ONLY.
-- Dependencies: WORKSPACE-IDENTITY-CORE-DRAFT, G15 membership lifecycle,
-- and WORKSPACE-AUDIT-EVENTS-DRAFT (including role_before/role_after).
-- The trigger functions must be owned by a trusted migration role that can
-- append through FORCE RLS (Supabase postgres/BYPASSRLS). Browser roles get no
-- table write grants and cannot invoke these producer functions directly.


-- Additive compatibility for a staging database that already has the G19 read model.
alter table public.workspace_audit_events
  add column if not exists role_before text,
  add column if not exists role_after text;

alter table public.workspace_audit_events
  drop constraint if exists workspace_audit_events_event_type_check;
alter table public.workspace_audit_events
  add constraint workspace_audit_events_event_type_check check (event_type in (
    'account.created','account.updated','contact.created','contact.updated',
    'lead.created','lead.updated','opportunity.created','opportunity.updated',
    'task.created','task.updated','activity.created','activity.updated',
    'delivery_project.created','delivery_project.updated','touchpoint.created',
    'affiliate_campaign.created','affiliate_campaign.updated','affiliate_conversion.recorded',
    'commission.status_changed','payout.status_changed','expense.status_changed',
    'member.invited','member.invitation_revoked','member.activated','member.role_changed',
    'member.suspended','member.reactivated','data.exported'
  ));

create or replace function private.emit_workspace_membership_audit_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor uuid := (select auth.uid());
  v_event_type text;
begin
  if tg_op='INSERT' then
    insert into public.workspace_audit_events(
      workspace_id,actor_user_id,subject_user_id,event_domain,event_type,
      entity_table,entity_id,status_after,role_after
    ) values (
      new.workspace_id,coalesce(v_actor,new.user_id),new.user_id,'security',
      'member.activated','workspace_memberships',new.user_id,new.status,new.role
    );
    return new;
  end if;

  if old.role is distinct from new.role then
    insert into public.workspace_audit_events(
      workspace_id,actor_user_id,subject_user_id,event_domain,event_type,
      entity_table,entity_id,role_before,role_after
    ) values (
      new.workspace_id,coalesce(v_actor,new.user_id),new.user_id,'security',
      'member.role_changed','workspace_memberships',new.user_id,old.role,new.role
    );
  end if;

  if old.status is distinct from new.status then
    v_event_type := case
      when old.status='active' and new.status='suspended' then 'member.suspended'
      when old.status in ('suspended','invited') and new.status='active' then
        case when old.status='invited' then 'member.activated' else 'member.reactivated' end
      else null
    end;
    if v_event_type is not null then
      insert into public.workspace_audit_events(
        workspace_id,actor_user_id,subject_user_id,event_domain,event_type,
        entity_table,entity_id,status_before,status_after
      ) values (
        new.workspace_id,coalesce(v_actor,new.user_id),new.user_id,'security',
        v_event_type,'workspace_memberships',new.user_id,old.status,new.status
      );
    end if;
  end if;
  return new;
end;
$function$;

revoke all on function private.emit_workspace_membership_audit_event()
  from public,anon,authenticated;

drop trigger if exists workspace_membership_audit_feed_insert
  on private.workspace_memberships;
drop trigger if exists workspace_membership_audit_feed_update
  on private.workspace_memberships;

create trigger workspace_membership_audit_feed_insert
  after insert on private.workspace_memberships
  for each row execute function private.emit_workspace_membership_audit_event();

create trigger workspace_membership_audit_feed_update
  after update of role,status on private.workspace_memberships
  for each row execute function private.emit_workspace_membership_audit_event();


create or replace function private.emit_workspace_invitation_audit_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if tg_op='INSERT' then
    insert into public.workspace_audit_events(
      workspace_id,actor_user_id,event_domain,event_type,entity_table,entity_id,status_after
    ) values (
      new.workspace_id,new.created_by,'security','member.invited',
      'workspace_invitations',new.id,'pending'
    );
    return new;
  end if;

  if old.status='pending' and new.status='revoked' then
    insert into public.workspace_audit_events(
      workspace_id,actor_user_id,event_domain,event_type,entity_table,entity_id,
      status_before,status_after
    ) values (
      new.workspace_id,new.revoked_by,'security','member.invitation_revoked',
      'workspace_invitations',new.id,'pending','revoked'
    );
  end if;
  return new;
end;
$function$;

revoke all on function private.emit_workspace_invitation_audit_event()
  from public,anon,authenticated;

drop trigger if exists workspace_invitation_audit_feed_insert
  on private.workspace_invitations;
drop trigger if exists workspace_invitation_audit_feed_update
  on private.workspace_invitations;

create trigger workspace_invitation_audit_feed_insert
  after insert on private.workspace_invitations
  for each row execute function private.emit_workspace_invitation_audit_event();

create trigger workspace_invitation_audit_feed_update
  after update of status on private.workspace_invitations
  for each row execute function private.emit_workspace_invitation_audit_event();

comment on function private.emit_workspace_membership_audit_event() is
  'Trusted transactional producer for redacted workspace membership security events.';
comment on function private.emit_workspace_invitation_audit_event() is
  'Trusted transactional producer for invitation create/revoke events; never copies email or token digest.';
