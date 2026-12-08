import { describe, expect, it } from 'vitest';
import { hasWorkspacePermission } from './workspacePermissions';
import { canUseWorkspaceAction } from './workspaceUiAccess';

describe('workspace UI action gates', () => {
  it('preserves legacy single-user behavior while workspace mode is disabled', () => {
    expect(canUseWorkspaceAction(false, () => false, 'crm.write')).toBe(true);
    expect(canUseWorkspaceAction(false, () => false, 'modules.configure')).toBe(true);
  });

  it('allows workspace-wide CRM and sales writes only for owner, admin and manager', () => {
    for (const role of ['owner', 'admin', 'manager']) {
      expect(canUseWorkspaceAction(true, permission => hasWorkspacePermission(role, permission), 'crm.write')).toBe(true);
      expect(canUseWorkspaceAction(true, permission => hasWorkspacePermission(role, permission), 'sales.write')).toBe(true);
    }
    for (const role of ['operator', 'analyst', 'finance_viewer']) {
      expect(canUseWorkspaceAction(true, permission => hasWorkspacePermission(role, permission), 'crm.write')).toBe(false);
      expect(canUseWorkspaceAction(true, permission => hasWorkspacePermission(role, permission), 'sales.write')).toBe(false);
    }
  });

  it('allows operators only the assigned-record CRM and sales UI capabilities', () => {
    expect(canUseWorkspaceAction(true, permission => hasWorkspacePermission('operator', permission), 'crm.write', 'crm.write.assigned', true)).toBe(true);
    expect(canUseWorkspaceAction(true, permission => hasWorkspacePermission('operator', permission), 'sales.write', 'sales.write.assigned', true)).toBe(true);
    expect(canUseWorkspaceAction(true, permission => hasWorkspacePermission('analyst', permission), 'crm.write', 'crm.write.assigned')).toBe(false);
    expect(canUseWorkspaceAction(true, permission => hasWorkspacePermission('finance_viewer', permission), 'sales.write', 'sales.write.assigned')).toBe(false);
    expect(canUseWorkspaceAction(true, () => false, 'crm.write')).toBe(false);
    expect(canUseWorkspaceAction(true, permission => hasWorkspacePermission('operator', permission), 'crm.write', 'crm.write.assigned')).toBe(false);
  });

  it('keeps full writers enabled while withholding assigned-only edits until tenant readiness', () => {
    const ownerCan = (permission: Parameters<typeof hasWorkspacePermission>[1]) => hasWorkspacePermission('owner', permission);
    const operatorCan = (permission: Parameters<typeof hasWorkspacePermission>[1]) => hasWorkspacePermission('operator', permission);
    expect(canUseWorkspaceAction(true, ownerCan, 'crm.write', 'crm.write.assigned', false)).toBe(true);
    expect(canUseWorkspaceAction(true, operatorCan, 'crm.write', 'crm.write.assigned', false)).toBe(false);
    expect(canUseWorkspaceAction(true, operatorCan, 'crm.write', 'crm.write.assigned', true)).toBe(true);
  });

  it('allows operator operations writes but keeps analyst and finance viewer read-only', () => {
    expect(canUseWorkspaceAction(true, permission => hasWorkspacePermission('operator', permission), 'operations.write')).toBe(true);
    expect(canUseWorkspaceAction(true, permission => hasWorkspacePermission('analyst', permission), 'operations.write')).toBe(false);
    expect(canUseWorkspaceAction(true, permission => hasWorkspacePermission('finance_viewer', permission), 'operations.write')).toBe(false);
  });

  it('restricts monetization configuration to owner and admin', () => {
    for (const role of ['owner', 'admin']) {
      expect(canUseWorkspaceAction(true, permission => hasWorkspacePermission(role, permission), 'modules.configure')).toBe(true);
    }
    for (const role of ['manager', 'operator', 'analyst', 'finance_viewer']) {
      expect(canUseWorkspaceAction(true, permission => hasWorkspacePermission(role, permission), 'modules.configure')).toBe(false);
    }
  });
});
