import type { WorkspacePermission } from './workspacePermissions';

/**
 * Workspace permissions are a UI capability hint only. Preserve the existing
 * single-user/legacy experience while the workspace feature flag is disabled.
 * When workspace mode is enabled, defer to the authenticated membership role.
 */
export function canUseWorkspaceAction(
  workspaceEnabled: boolean,
  can: (permission: WorkspacePermission) => boolean,
  permission: WorkspacePermission
): boolean {
  return !workspaceEnabled || can(permission);
}
