import { useLocation } from 'react-router-dom';
import {
  createContext,
  useCallback,
  useContext,
  useMemo,
  useRef,
  useState,
  type PropsWithChildren
} from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import type { SupabaseClient } from '@supabase/supabase-js';
import { getSupabaseClient } from '../../integrations/supabase/client';
import { useAuth } from '../auth/AuthProvider';
import { hasWorkspacePermission, type WorkspacePermission, type WorkspaceRole } from './workspacePermissions';

export type WorkspaceMembership = {
  workspace_id: string;
  workspace_name: string;
  workspace_kind: 'personal' | 'organization';
  owner_user_id: string;
  role: WorkspaceRole;
  status: 'active';
};

type WorkspaceContextValue = {
  enabled: boolean;
  tenantDataReady: boolean;
  operatorAssignmentReady: boolean;
  memberships: WorkspaceMembership[];
  activeWorkspace: WorkspaceMembership | null;
  setActiveWorkspaceId: (workspaceId: string) => void;
  can: (permission: WorkspacePermission) => boolean;
};

const defaultValue: WorkspaceContextValue = {
  enabled: false,
  tenantDataReady: false,
  operatorAssignmentReady: false,
  memberships: [],
  activeWorkspace: null,
  setActiveWorkspaceId: () => undefined,
  can: () => false
};

const WorkspaceContext = createContext<WorkspaceContextValue>(defaultValue);

export function useWorkspace(): WorkspaceContextValue {
  return useContext(WorkspaceContext);
}

export default function WorkspaceProvider({ children }: PropsWithChildren) {
  const { user } = useAuth();
  const location = useLocation();
  const isInviteRoute = location.pathname === '/workspace-invite';
  const enabled = import.meta.env.VITE_ENABLE_WORKSPACES === 'true';
  const tenantDataReady = import.meta.env.VITE_ENABLE_TENANT_DATA === 'true';
  const operatorAssignmentReady = tenantDataReady && import.meta.env.VITE_ENABLE_OPERATOR_ASSIGNMENT_UI === 'true';
  const [selectedWorkspaceId, setSelectedWorkspaceId] = useState('');
  const workspaceSwitchSequence = useRef(0);
  const queryClient = useQueryClient();

  const membershipsQuery = useQuery({
    queryKey: ['workspace-memberships', user?.id],
    enabled: Boolean(enabled && user),
    queryFn: async (): Promise<WorkspaceMembership[]> => {
      const client = getSupabaseClient() as unknown as SupabaseClient;
      const { data, error } = await client.rpc('get_my_workspace_memberships');
      if (error) throw error;
      return (data ?? []) as unknown as WorkspaceMembership[];
    },
    staleTime: 30_000
  });

  const memberships = useMemo(() => membershipsQuery.data ?? [], [membershipsQuery.data]);
  const activeWorkspace = memberships.find((item) => item.workspace_id === selectedWorkspaceId)
    ?? memberships[0]
    ?? null;

  const setActiveWorkspaceId = useCallback((workspaceId: string) => {
    // Only an active membership returned by the server may become the UI scope.
    if (!memberships.some((membership) => membership.workspace_id === workspaceId)) return;
    if (workspaceId === activeWorkspace?.workspace_id) return;

    // If a user changes selection repeatedly, only the latest request may commit.
    const switchSequence = ++workspaceSwitchSequence.current;
    const isBusinessDataQuery = (query: { queryKey: readonly unknown[] }) =>
      query.queryKey[0] !== 'workspace-memberships';
    void queryClient.cancelQueries({ predicate: isBusinessDataQuery }).then(() => {
      if (switchSequence !== workspaceSwitchSequence.current) return;
      queryClient.removeQueries({ predicate: isBusinessDataQuery });
      setSelectedWorkspaceId(workspaceId);
    });
  }, [activeWorkspace?.workspace_id, memberships, queryClient]);

  const can = useCallback((permission: WorkspacePermission) =>
    Boolean(activeWorkspace && hasWorkspacePermission(activeWorkspace.role, permission)),
  [activeWorkspace]);

  const value = useMemo<WorkspaceContextValue>(() => ({
    enabled,
    tenantDataReady,
    operatorAssignmentReady,
    memberships,
    activeWorkspace,
    setActiveWorkspaceId,
    can
  }), [enabled, tenantDataReady, operatorAssignmentReady, memberships, activeWorkspace, setActiveWorkspaceId, can]);

  if (!isInviteRoute && enabled && user && membershipsQuery.isLoading) {
    return <main className="workspace-gate"><p role="status">Загружаем доступные рабочие области…</p></main>;
  }

  if (!isInviteRoute && enabled && user && membershipsQuery.isError) {
    return (
      <main className="workspace-gate">
        <h1>Рабочие области пока недоступны</h1>
        <p role="alert">Не удалось проверить членство. Доступ к рабочим данным закрыт. Проверьте миграцию workspace identity и повторите попытку.</p>
      </main>
    );
  }

  if (!isInviteRoute && enabled && user && !activeWorkspace) {
    return (
      <main className="workspace-gate">
        <h1>Нет активной рабочей области</h1>
        <p role="alert">Для этой учётной записи не найдено активного членства. Доступ к бизнес-данным закрыт.</p>
      </main>
    );
  }

  if (!isInviteRoute && enabled && user && activeWorkspace && !tenantDataReady) {
    return (
      <main className="workspace-gate">
        <p className="eyebrow">KAPAY Revenue OS · Workspace preview</p>
        <h1>Контекст рабочей области подключён</h1>
        <label htmlFor="workspace-preview-select">Рабочая область</label>
        <select
          id="workspace-preview-select"
          value={activeWorkspace.workspace_id}
          onChange={(event) => setActiveWorkspaceId(event.target.value)}
        >
          {memberships.map((membership) => (
            <option key={membership.workspace_id} value={membership.workspace_id}>
              {membership.workspace_name} · {membership.role}
            </option>
          ))}
        </select>
        <p>Членство подтверждено для {memberships.length} рабочей области(ей).</p>
        <p className="workspace-gate-note">Бизнес-модули пока заблокированы: таблицы CRM, продаж и монетизации ещё не переведены на workspace_id и проверенные RLS-политики. Это защитное ограничение нельзя отключать до завершения миграции данных.</p>
      </main>
    );
  }

  return <WorkspaceContext.Provider value={value}>{children}</WorkspaceContext.Provider>;
}
