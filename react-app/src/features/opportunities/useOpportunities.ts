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

type OpportunityRow = Database['public']['Tables']['opportunities']['Row'];
export type OpportunitySummary = Pick<OpportunityRow, 'id' | 'title' | 'stage' | 'amount' | 'currency' | 'probability' | 'expected_close_date' | 'account_id' | 'contact_id' | 'owner_id' | 'notes'>;
export type OpportunityInput = Pick<Database['public']['Tables']['opportunities']['Insert'], 'direction_id' | 'account_id' | 'contact_id' | 'title' | 'stage' | 'amount' | 'currency' | 'probability' | 'expected_close_date' | 'owner_id' | 'notes'>;

export function useOpportunities(directionId: string) {
  const { user } = useAuth();
  const workspace = useWorkspace();
  const workspaceId = workspace.enabled ? workspace.activeWorkspace?.workspace_id : null;
  const enabled = Boolean(user && directionId && (!workspace.enabled || workspaceId));
  const queryKey = workspaceId
    ? workspaceQueryKey('opportunities', requireWorkspaceScope({ userId: user?.id, workspaceId }), directionId)
    : ['opportunities', user?.id, directionId];

  return useQuery({
    queryKey,
    enabled,
    queryFn: async ({ signal }): Promise<OpportunitySummary[]> => {
      if (!user) throw new Error('Необходима авторизация.');
      if (workspace.enabled) requireWorkspaceScope({ userId: user.id, workspaceId });
      let query = (getSupabaseClient() as unknown as SupabaseClient).from('opportunities')
        .select('id,title,stage,amount,currency,probability,expected_close_date,account_id,contact_id,owner_id,notes')
        .eq('direction_id', directionId);
      if (workspaceId) query = query.eq('workspace_id', workspaceId);
      query = query.abortSignal(signal);
      const { data, error } = await query.order('expected_close_date', { ascending: true });
      if (error) throw error;
      return (data ?? []) as OpportunitySummary[];
    }
  });
}

export function useSaveOpportunity() {
  const { user } = useAuth();
  const workspace = useWorkspace();
  const workspaceId = workspace.enabled ? workspace.activeWorkspace?.workspace_id : null;
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: async ({ id, values }: { id?: string; values: OpportunityInput }) => {
      if (!user) throw new Error('Необходима авторизация.');
      if (workspace.enabled) requireWorkspaceScope({ userId: user.id, workspaceId });
      const client = getSupabaseClient() as unknown as SupabaseClient;
      if (id) {
        let query = client.from('opportunities').update(values).eq('id', id);
        if (workspaceId) query = query.eq('workspace_id', workspaceId);
        const { data, error } = await query.select('id').single();
        if (error) throw error;
        return data;
      }
      const payload = { ...values, owner_id: values.owner_id ?? user.id };
      const insertPayload = workspaceId ? withWorkspaceId(payload, workspaceId) : payload;
      const { data, error } = await client.from('opportunities').insert(insertPayload).select('id').single();
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['opportunities', user?.id] });
      await queryClient.invalidateQueries({ queryKey: ['analytics', user?.id] });
    }
  });
}
