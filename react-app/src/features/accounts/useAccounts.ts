import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import type { SupabaseClient } from '@supabase/supabase-js';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import {
  requireCrmTenantScope,
  requireWorkspaceScope,
  withWorkspaceId,
  workspaceQueryKey
} from '../workspaces/workspaceDataContract';

type AccountRow = Database['public']['Tables']['accounts']['Row'];
export type AccountSummary = Pick<AccountRow,
  'id' | 'name' | 'website' | 'industry' | 'company_size' | 'country' | 'city' | 'notes' | 'status'
>;
export type AccountInput = Pick<Database['public']['Tables']['accounts']['Insert'],
  'name' | 'website' | 'industry' | 'company_size' | 'country' | 'city' | 'notes' | 'status'
>;

export function useAccounts() {
  const { user } = useAuth();
  const workspace = useWorkspace();
  const workspaceId = workspace.enabled ? workspace.activeWorkspace?.workspace_id : null;
  const queryKey = workspaceId
    ? workspaceQueryKey('accounts', requireWorkspaceScope({
      userId: user?.id,
      workspaceId,
      workspacesEnabled: workspace.enabled,
      tenantDataReady: workspace.tenantDataReady
    }))
    : ['accounts', user?.id];

  return useQuery({
    queryKey,
    enabled: Boolean(user),
    retry: false,
    queryFn: async ({ signal }): Promise<AccountSummary[]> => {
      if (!user) throw new Error('Необходима авторизация.');
      const scope = requireCrmTenantScope({
        userId: user.id,
        workspaceId,
        workspacesEnabled: workspace.enabled,
        tenantDataReady: workspace.tenantDataReady
      });
      const query = (getSupabaseClient() as unknown as SupabaseClient)
        .from('accounts')
        .select('id,name,website,industry,company_size,country,city,notes,status')
        .eq('workspace_id', scope.workspaceId)
        .order('name', { ascending: true })
        .abortSignal(signal);
      const { data, error } = await query;
      if (error) throw error;
      return (data ?? []) as AccountSummary[];
    }
  });
}

export function useSaveAccount() {
  const { user } = useAuth();
  const workspace = useWorkspace();
  const workspaceId = workspace.enabled ? workspace.activeWorkspace?.workspace_id : null;
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: async ({ id, values }: { id?: string; values: AccountInput }) => {
      const scope = requireCrmTenantScope({
        userId: user?.id,
        workspaceId,
        workspacesEnabled: workspace.enabled,
        tenantDataReady: workspace.tenantDataReady
      });
      const client = getSupabaseClient() as unknown as SupabaseClient;
      if (id) {
        const { data, error } = await client.from('accounts')
          .update(values)
          .eq('id', id)
          .eq('workspace_id', scope.workspaceId)
          .select('id')
          .single();
        if (error) throw error;
        return data;
      }
      const payload = withWorkspaceId({ ...values, created_by: scope.userId }, scope.workspaceId);
      const { data, error } = await client.from('accounts').insert(payload).select('id').single();
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['accounts', user?.id] });
    }
  });
}
