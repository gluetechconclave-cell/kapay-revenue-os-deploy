import { describe, expect, it } from 'vitest';
import {
  requireCrmTenantScope,
  requireWorkspaceScope,
  withWorkspaceId,
  workspaceQueryKey,
  workspaceRowFilter
} from './workspaceDataContract';

describe('workspace data contract', () => {
  it('rejects a missing authenticated user', () => {
    expect(() => requireWorkspaceScope({ workspaceId: 'workspace-a' }))
      .toThrow('Необходима авторизация.');
  });

  it('rejects a missing active workspace', () => {
    expect(() => requireWorkspaceScope({ userId: 'user-a' }))
      .toThrow('Не выбрана активная рабочая область.');
  });

  it('resolves an authenticated workspace scope', () => {
    expect(requireWorkspaceScope({ userId: 'user-a', workspaceId: 'workspace-a' }))
      .toEqual({ userId: 'user-a', workspaceId: 'workspace-a' });
  });

  it('blocks CRM access unless both workspace and tenant data gates are enabled', () => {
    expect(() => requireCrmTenantScope({ userId: 'user-a', workspaceId: 'workspace-a', workspacesEnabled: false, tenantDataReady: false }))
      .toThrow('Доступ к CRM закрыт до завершения изоляции данных.');
    expect(() => requireCrmTenantScope({ userId: 'user-a', workspaceId: 'workspace-a', workspacesEnabled: true, tenantDataReady: false }))
      .toThrow('Доступ к CRM закрыт до завершения изоляции данных.');
    expect(() => requireCrmTenantScope({ userId: 'user-a', workspaceId: 'workspace-a', workspacesEnabled: true, tenantDataReady: true }))
      .not.toThrow();
  });

  it('includes user and workspace in every tenant query key', () => {
    const scopeA = requireWorkspaceScope({ userId: 'user-a', workspaceId: 'workspace-a' });
    const scopeB = requireWorkspaceScope({ userId: 'user-a', workspaceId: 'workspace-b' });

    expect(workspaceQueryKey('accounts', scopeA)).toEqual(['accounts', 'user-a', 'workspace-a']);
    expect(workspaceQueryKey('accounts', scopeB)).toEqual(['accounts', 'user-a', 'workspace-b']);
    expect(workspaceQueryKey('leads', scopeA, 'direction-1', 'open'))
      .toEqual(['leads', 'user-a', 'workspace-a', 'direction-1', 'open']);
  });

  it('attaches the active workspace to insert payloads', () => {
    expect(withWorkspaceId({ name: 'Example account' }, 'workspace-a'))
      .toEqual({ name: 'Example account', workspace_id: 'workspace-a' });
  });

  it('rejects payloads attempting to target another workspace', () => {
    expect(() => withWorkspaceId({ name: 'Example', workspace_id: 'workspace-b' }, 'workspace-a'))
      .toThrow('Нельзя записать данные в другую рабочую область.');
  });

  it('builds workspace-scoped row filters for updates and deletes', () => {
    expect(workspaceRowFilter('record-1', 'workspace-a'))
      .toEqual({ id: 'record-1', workspace_id: 'workspace-a' });
    expect(() => workspaceRowFilter('', 'workspace-a'))
      .toThrow('Для изменения записи необходимы ID и рабочая область.');
  });
});
