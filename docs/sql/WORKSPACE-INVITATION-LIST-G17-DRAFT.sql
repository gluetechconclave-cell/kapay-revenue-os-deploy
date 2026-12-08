-- G17 owner/admin-only pending invitation directory — REVIEW DRAFT ONLY.
-- Depends on G15 private.workspace_invitations and G16 membership API.
-- Not installed in Supabase; validate only after workspace identity and G15 staging migration.

create or replace function public.list_workspace_invitations(p_workspace_id uuid)
returns table (
  invitation_id uuid,
  email text,
  role text,
  expires_at timestamptz,
  created_at timestamptz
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
    where actor_membership.workspace_id = p_workspace_id
      and actor_membership.user_id = auth.uid()
      and actor_membership.status = 'active'
      and actor_membership.role in ('owner', 'admin')
  ) then
    raise exception 'workspace_invitation_list_unavailable';
  end if;

  return query
    select i.id, i.email_normalized, i.role, i.expires_at, i.created_at
    from private.workspace_invitations i
    where i.workspace_id = p_workspace_id
      and i.status = 'pending'
      and i.expires_at > now()
    order by i.created_at desc, i.id;
end;
$function$;

revoke all on function public.list_workspace_invitations(uuid) from public, anon;
grant execute on function public.list_workspace_invitations(uuid) to authenticated;

comment on function public.list_workspace_invitations(uuid) is
  'Owner/admin-only list of unexpired pending invitations; returns no token digest or raw token.';
