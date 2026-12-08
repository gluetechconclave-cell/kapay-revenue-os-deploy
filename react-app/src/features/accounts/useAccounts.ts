import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import type { SupabaseClient } from '@supabase/supabase-js';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import {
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
  const enabled = Boolean(user && (!workspace.enabled || workspaceId));
  const queryKey = workspaceId
    ? workspaceQueryKey('accounts', requireWorkspaceScope({ userId: user?.id, workspaceId }))
    : ['accounts', user?.id];

  return useQuery({
    queryKey,
    enabled,
    queryFn: async ({ signal }): Promise<AccountSummary[]> => {
      if (!user) throw new Error('Необходима авторизация.');
      if (workspace.enabled) {
        requireWorkspaceScope({ userId: user.id, workspaceId });
      }
      let query = (getSupabaseClient() as unknown as SupabaseClient)
        .from('accounts')
        .select('id,name,website,industry,company_size,country,city,notes,status');
      if (workspaceId) query = query.eq('workspace_id', workspaceId);
      query = query.abortSignal(signal);
      const { data, error } = await query.order('name', { ascending: true });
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
      if (!user) throw new Error('Необходима авторизация.');
      if (workspace.enabled) {
        requireWorkspaceScope({ userId: user.id, workspaceId });
      }
      const client = getSupabaseClient() as unknown as SupabaseClient;
      if (id) {
        let query = client.from('accounts').update(values).eq('id', id);
        if (workspaceId) query = query.eq('workspace_id', workspaceId);
        const { data, error } = await query.select('id').single();
        if (error) throw error;
        return data;
      }
      const payload = { ...values, created_by: user.id };
      const insertPayload = workspaceId ? withWorkspaceId(payload, workspaceId) : payload;
      const { data, error } = await client.from('accounts').insert(insertPayload).select('id').single();
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['accounts', user?.id] });
    }
  });
}
