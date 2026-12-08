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

type ContactRow = Database['public']['Tables']['contacts']['Row'];
export type ContactSummary = Pick<ContactRow,
  'id' | 'full_name' | 'email' | 'phone' | 'job_title' | 'account_id' | 'notes'
>;
export type ContactInput = Pick<Database['public']['Tables']['contacts']['Insert'],
  'full_name' | 'email' | 'phone' | 'job_title' | 'account_id' | 'notes'
>;

export function useContacts() {
  const { user } = useAuth();
  const workspace = useWorkspace();
  const workspaceId = workspace.enabled ? workspace.activeWorkspace?.workspace_id : null;
  const queryKey = workspaceId
    ? workspaceQueryKey('contacts', requireWorkspaceScope({
      userId: user?.id,
      workspaceId,
      workspacesEnabled: workspace.enabled,
      tenantDataReady: workspace.tenantDataReady
    }))
    : ['contacts', user?.id];

  return useQuery({
    queryKey,
    enabled: Boolean(user),
    retry: false,
    queryFn: async ({ signal }): Promise<ContactSummary[]> => {
      if (!user) throw new Error('Необходима авторизация.');
      const scope = requireCrmTenantScope({
        userId: user.id,
        workspaceId,
        workspacesEnabled: workspace.enabled,
        tenantDataReady: workspace.tenantDataReady
      });
      const query = (getSupabaseClient() as unknown as SupabaseClient)
        .from('contacts')
        .select('id,full_name,email,phone,job_title,account_id,notes')
        .eq('workspace_id', scope.workspaceId)
        .order('full_name', { ascending: true })
        .abortSignal(signal);
      const { data, error } = await query;
      if (error) throw error;
      return (data ?? []) as ContactSummary[];
    }
  });
}

export function useSaveContact() {
  const { user } = useAuth();
  const workspace = useWorkspace();
  const workspaceId = workspace.enabled ? workspace.activeWorkspace?.workspace_id : null;
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: async ({ id, values }: { id?: string; values: ContactInput }) => {
      const scope = requireCrmTenantScope({
        userId: user?.id,
        workspaceId,
        workspacesEnabled: workspace.enabled,
        tenantDataReady: workspace.tenantDataReady
      });
      const client = getSupabaseClient() as unknown as SupabaseClient;
      if (id) {
        const { data, error } = await client.from('contacts')
          .update(values)
          .eq('id', id)
          .eq('workspace_id', scope.workspaceId)
          .select('id')
          .single();
        if (error) throw error;
        return data;
      }
      const payload = withWorkspaceId({ ...values, created_by: scope.userId }, scope.workspaceId);
      const { data, error } = await client.from('contacts').insert(payload).select('id').single();
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['contacts', user?.id] });
    }
  });
}
