export type WorkspaceScopeInput = {
  userId?: string | null;
  workspaceId?: string | null;
};

export type WorkspaceScope = {
  userId: string;
  workspaceId: string;
};

/**
 * Resolve the minimum trusted client context required before a tenant query.
 * Database RLS remains the authorization boundary; this prevents accidental
 * unscoped requests and cache collisions in the React application.
 */
export function requireWorkspaceScope(input: WorkspaceScopeInput): WorkspaceScope {
  if (!input.userId) {
    throw new Error('Необходима авторизация.');
  }
  if (!input.workspaceId) {
    throw new Error('Не выбрана активная рабочая область.');
  }
  return { userId: input.userId, workspaceId: input.workspaceId };
}

/**
 * Tenant query keys always include both the authenticated user and workspace.
 * Additional segments may contain direction IDs, filters, pagination cursors, etc.
 */
export function workspaceQueryKey(
  resource: string,
  scope: WorkspaceScope,
  ...segments: readonly unknown[]
): readonly unknown[] {
  return [resource, scope.userId, scope.workspaceId, ...segments] as const;
}

/**
 * Attach the selected workspace as a requested data scope for inserts.
 * Reject a conflicting caller-supplied workspace_id instead of silently
 * allowing a payload to switch tenants. The database must still validate it.
 */
export function withWorkspaceId<T extends Record<string, unknown>>(
  payload: T,
  workspaceId: string
): T & { workspace_id: string } {
  if (!workspaceId) {
    throw new Error('Не выбрана активная рабочая область.');
  }
  const requestedWorkspaceId = payload.workspace_id;
  if (
    typeof requestedWorkspaceId === 'string' &&
    requestedWorkspaceId !== workspaceId
  ) {
    throw new Error('Нельзя записать данные в другую рабочую область.');
  }
  return { ...payload, workspace_id: workspaceId };
}

/**
 * Include workspace_id in ID-based update/delete predicates. This is
 * defense-in-depth only; RLS must independently reject cross-tenant access.
 */
export function workspaceRowFilter(id: string, workspaceId: string) {
  if (!id || !workspaceId) {
    throw new Error('Для изменения записи необходимы ID и рабочая область.');
  }
  return { id, workspace_id: workspaceId } as const;
}
