import type { WorkspacePermission } from './workspacePermissions';

/**
 * Workspace permissions are UI capability hints only. Preserve the existing
 * single-user/legacy experience while workspace mode is disabled. Supabase
 * RLS and trusted server-side functions remain the authorization boundary.
 */
export function canUseWorkspaceAction(
  workspaceEnabled: boolean,
  can: (permission: WorkspacePermission) => boolean,
  permission: WorkspacePermission,
  assignedPermission?: WorkspacePermission
): boolean {
  return !workspaceEnabled || can(permission) || Boolean(assignedPermission && can(assignedPermission));
}
