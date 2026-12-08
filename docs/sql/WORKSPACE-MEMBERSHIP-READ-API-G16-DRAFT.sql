-- G16 read-only workspace member listing — REVIEW DRAFT ONLY.
-- Depends on WORKSPACE-IDENTITY-CORE-DRAFT.sql and G15 lifecycle draft.
-- Do not install in Supabase before isolated and staging validation.

create or replace function public.list_workspace_members(p_workspace_id uuid)
returns table (
  member_user_id uuid,
  member_email text,
  member_role text,
  member_status text,
  joined_at timestamptz,
  updated_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null or not exists (
    select 1
    from private.workspace_memberships actor_membership
    where actor_membership.workspace_id=p_workspace_id
      and actor_membership.user_id=auth.uid()
      and actor_membership.status='active'
      and actor_membership.role in ('owner','admin')
  ) then
    raise exception 'workspace_member_list_unavailable';
  end if;
  return query
    select wm.user_id,u.email::text,wm.role,wm.status,wm.created_at,wm.updated_at
    from private.workspace_memberships wm
    join auth.users u on u.id=wm.user_id
    where wm.workspace_id=p_workspace_id
    order by wm.created_at asc,wm.user_id asc;
end;
$function$;

revoke all on function public.list_workspace_members(uuid) from public,anon;
grant execute on function public.list_workspace_members(uuid) to authenticated;

comment on function public.list_workspace_members(uuid) is
  'Owner/admin-only member directory; email addresses are returned only to authorized workspace managers.';
