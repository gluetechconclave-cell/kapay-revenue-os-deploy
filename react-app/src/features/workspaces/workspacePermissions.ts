export const WORKSPACE_ROLES = [
  'owner',
  'admin',
  'manager',
  'operator',
  'analyst',
  'finance_viewer'
] as const;

export type WorkspaceRole = (typeof WORKSPACE_ROLES)[number];

export const WORKSPACE_PERMISSIONS = [
  'workspace.read',
  'module.read.full',
  'module.read.finance_summary',
  'crm.read',
  'crm.write',
  'crm.write.assigned',
  'sales.read',
  'sales.write',
  'sales.write.assigned',
  'operations.read',
  'operations.write',
  'members.manage',
  'modules.configure',
  'audit.operations.read',
  'audit.finance.read',
  'audit.security.read',
  'finance.summary.read',
  'finance.personal_data.read',
  'commissions.approve',
  'payouts.execute',
  'records.delete'
] as const;

export type WorkspacePermission = (typeof WORKSPACE_PERMISSIONS)[number];

const ROLE_PERMISSIONS: Readonly<Record<WorkspaceRole, ReadonlySet<WorkspacePermission>>> = {
  owner: new Set([
    'workspace.read', 'module.read.full', 'crm.read', 'crm.write',
    'sales.read', 'sales.write', 'operations.read', 'operations.write',
    'members.manage', 'modules.configure', 'audit.operations.read',
    'audit.finance.read', 'audit.security.read', 'finance.summary.read'
  ]),
  admin: new Set([
    'workspace.read', 'module.read.full', 'crm.read', 'crm.write',
    'sales.read', 'sales.write', 'operations.read', 'operations.write',
    'members.manage', 'modules.configure', 'audit.operations.read',
    'audit.finance.read', 'audit.security.read', 'finance.summary.read'
  ]),
  manager: new Set([
    'workspace.read', 'module.read.full', 'crm.read', 'crm.write',
    'sales.read', 'sales.write', 'operations.read', 'operations.write',
    'audit.operations.read'
  ]),
  operator: new Set([
    'workspace.read', 'module.read.full', 'crm.read', 'crm.write.assigned',
    'sales.read', 'sales.write.assigned', 'operations.read', 'operations.write'
  ]),
  analyst: new Set([
    'workspace.read', 'module.read.full', 'crm.read', 'sales.read',
    'operations.read', 'audit.operations.read'
  ]),
  finance_viewer: new Set([
    'workspace.read', 'module.read.finance_summary',
    'audit.finance.read', 'finance.summary.read'
  ])
};

/**
 * UI capability hint only. Every operation must still be independently
 * authorized by Supabase RLS/SQL grants or a trusted server-side function.
 */
export function hasWorkspacePermission(
  role: WorkspaceRole | string | null | undefined,
  permission: WorkspacePermission
): boolean {
  if (!role || !WORKSPACE_ROLES.includes(role as WorkspaceRole)) return false;
  return ROLE_PERMISSIONS[role as WorkspaceRole].has(permission);
}

/** Permissions intentionally unavailable through ordinary workspace roles. */
export const WORKSPACE_CRITICAL_ACTIONS_REQUIRE_SEPARATE_APPROVAL = [
  'commissions.approve',
  'payouts.execute',
  'finance.personal_data.read',
  'records.delete'
] as const;
