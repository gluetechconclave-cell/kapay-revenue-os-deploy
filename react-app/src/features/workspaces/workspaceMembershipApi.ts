import { getSupabaseClient } from '../../integrations/supabase/client';

export type WorkspaceMember = {
  member_user_id: string;
  member_email: string | null;
  member_role: string;
  member_status: string;
  joined_at: string | null;
  updated_at: string | null;
};

export type WorkspaceInvitation = {
  invitation_id: string;
  email: string;
  role: string;
  expires_at: string;
  created_at: string;
};

export type WorkspaceInviteRole = 'admin' | 'manager' | 'operator' | 'analyst' | 'finance_viewer';
export type WorkspaceMemberRole = Exclude<WorkspaceInviteRole, 'admin'> | 'admin';

type MembershipResponse<T> = T & { ok?: boolean; error?: string };

export function isValidInvitationEmail(value: string): boolean {
  const email = value.trim();
  return email.length >= 3 && email.length <= 320 &&
    /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);
}

export function readInvitationToken(search: string): string | null {
  const token = new URLSearchParams(search).get('token');
  return token && token.length >= 32 && token.length <= 512 ? token : null;
}

async function invoke<T>(body: Record<string, unknown>): Promise<T> {
  const { data, error } = await getSupabaseClient().functions.invoke('workspace-membership', { body });
  if (error || !data || typeof data !== 'object' || (data as MembershipResponse<unknown>).ok !== true) {
    throw new Error('workspace_membership_unavailable');
  }
  return data as T;
}

export async function listWorkspaceMembers(workspaceId: string): Promise<WorkspaceMember[]> {
  const response = await invoke<MembershipResponse<{ members: WorkspaceMember[] }>>({
    action: 'list', workspace_id: workspaceId
  });
  return Array.isArray(response.members) ? response.members : [];
}

export async function listWorkspaceInvitations(workspaceId: string): Promise<WorkspaceInvitation[]> {
  const response = await invoke<MembershipResponse<{ invitations: WorkspaceInvitation[] }>>({
    action: 'list_invitations', workspace_id: workspaceId
  });
  return Array.isArray(response.invitations) ? response.invitations : [];
}

export async function inviteWorkspaceMember(
  workspaceId: string, email: string, role: WorkspaceInviteRole
): Promise<{ invitation_id: string; invitation_url: string; expires_at: string; delivery: 'manual' }> {
  return invoke({
    action: 'invite', workspace_id: workspaceId, email: email.trim().toLowerCase(), role
  });
}

export async function updateWorkspaceMember(
  workspaceId: string, member: WorkspaceMember, role: WorkspaceMemberRole, status: 'active' | 'suspended'
): Promise<void> {
  await invoke({
    action: 'member_update', workspace_id: workspaceId,
    target_user_id: member.member_user_id, new_role: role, new_status: status,
    reason_code: status === member.member_status ? 'role_updated' : status === 'suspended' ? 'access_suspended' : 'access_reactivated'
  });
}

export async function revokeWorkspaceInvitation(workspaceId: string, invitationId: string): Promise<void> {
  await invoke({
    action: 'revoke', workspace_id: workspaceId, invitation_id: invitationId,
    reason_code: 'invitation_revoked'
  });
}

export async function acceptWorkspaceInvitation(token: string): Promise<void> {
  await invoke({ action: 'accept', token });
}
