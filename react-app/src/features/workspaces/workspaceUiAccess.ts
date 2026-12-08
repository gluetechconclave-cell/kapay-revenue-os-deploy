import type { WorkspacePermission } from './workspacePermissions';

/**
 * Workspace permissions are UI capability hints only. Preserve the existing
 * single-user/legacy experience while workspace mode is disabled. Assigned
 * record actions stay hidden until tenant data and assignment policies are ready.
 * Supabase RLS and trusted server-side functions remain the authorization boundary.
 */
export function canUseWorkspaceAction(
  workspaceEnabled: boolean,
  can: (permission: WorkspacePermission) => boolean,
  permission: WorkspacePermission,
  assignedPermission?: WorkspacePermission,
  assignmentReady = false
): boolean {
  return !workspaceEnabled ||
    can(permission) ||
    Boolean(assignmentReady && assignedPermission && can(assignedPermission));
}
