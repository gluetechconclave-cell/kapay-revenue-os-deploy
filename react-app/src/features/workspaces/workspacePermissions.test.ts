import { describe, expect, it } from 'vitest';
import {
  hasWorkspacePermission,
  WORKSPACE_CRITICAL_ACTIONS_REQUIRE_SEPARATE_APPROVAL,
  WORKSPACE_ROLES
} from './workspacePermissions';

describe('workspace role permission contract', () => {
  it('recognizes exactly the six supported workspace roles', () => {
    expect(WORKSPACE_ROLES).toEqual([
      'owner', 'admin', 'manager', 'operator', 'analyst', 'finance_viewer'
    ]);
    expect(hasWorkspacePermission('platform_admin', 'workspace.read')).toBe(false);
    expect(hasWorkspacePermission(null, 'workspace.read')).toBe(false);
  });

  it('limits member and module administration to owner and admin', () => {
    for (const role of ['owner', 'admin']) {
      expect(hasWorkspacePermission(role, 'members.manage')).toBe(true);
      expect(hasWorkspacePermission(role, 'modules.configure')).toBe(true);
    }
    for (const role of ['manager', 'operator', 'analyst', 'finance_viewer']) {
      expect(hasWorkspacePermission(role, 'members.manage')).toBe(false);
      expect(hasWorkspacePermission(role, 'modules.configure')).toBe(false);
    }
  });

  it('grants managers workspace-wide CRM/sales/operations writes but operators only assigned CRM/sales writes', () => {
    expect(hasWorkspacePermission('manager', 'crm.write')).toBe(true);
    expect(hasWorkspacePermission('manager', 'sales.write')).toBe(true);
    expect(hasWorkspacePermission('operator', 'crm.write')).toBe(false);
    expect(hasWorkspacePermission('operator', 'sales.write')).toBe(false);
    expect(hasWorkspacePermission('operator', 'crm.write.assigned')).toBe(true);
    expect(hasWorkspacePermission('operator', 'sales.write.assigned')).toBe(true);
    expect(hasWorkspacePermission('operator', 'operations.write')).toBe(true);
  });

  it('keeps analysts read-only and finance viewers limited to finance summaries', () => {
    for (const permission of ['crm.read', 'sales.read', 'operations.read', 'audit.operations.read'] as const) {
      expect(hasWorkspacePermission('analyst', permission)).toBe(true);
    }
    expect(hasWorkspacePermission('analyst', 'crm.write')).toBe(false);
    expect(hasWorkspacePermission('finance_viewer', 'module.read.finance_summary')).toBe(true);
    expect(hasWorkspacePermission('finance_viewer', 'finance.summary.read')).toBe(true);
    expect(hasWorkspacePermission('finance_viewer', 'module.read.full')).toBe(false);
    expect(hasWorkspacePermission('finance_viewer', 'crm.read')).toBe(false);
    expect(hasWorkspacePermission('finance_viewer', 'finance.personal_data.read')).toBe(false);
  });

  it('never grants critical financial actions or personal financial data to workspace roles', () => {
    for (const role of WORKSPACE_ROLES) {
      expect(hasWorkspacePermission(role, 'commissions.approve')).toBe(false);
      expect(hasWorkspacePermission(role, 'payouts.execute')).toBe(false);
      expect(hasWorkspacePermission(role, 'finance.personal_data.read')).toBe(false);
      expect(hasWorkspacePermission(role, 'records.delete')).toBe(false);
    }
    expect(WORKSPACE_CRITICAL_ACTIONS_REQUIRE_SEPARATE_APPROVAL).toContain('payouts.execute');
  });

  it('rejects unknown permissions at runtime through the closed permission map', () => {
    expect(hasWorkspacePermission('owner', 'unknown.permission' as never)).toBe(false);
  });
});
