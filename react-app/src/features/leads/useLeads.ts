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

type LeadRow = Database['public']['Tables']['leads']['Row'];
export type LeadSummary = Pick<LeadRow, 'id' | 'title' | 'status' | 'source' | 'score' | 'created_at' | 'account_id' | 'contact_id' | 'owner_id' | 'notes'>;
export type LeadInput = Pick<Database['public']['Tables']['leads']['Insert'], 'direction_id' | 'title' | 'account_id' | 'contact_id' | 'source' | 'status' | 'score' | 'owner_id' | 'notes'>;

export function useLeads(directionId: string) {
  const { user } = useAuth();
  const workspace = useWorkspace();
  const workspaceId = workspace.enabled ? workspace.activeWorkspace?.workspace_id : null;
  const enabled = Boolean(user && directionId && (!workspace.enabled || workspaceId));
  const queryKey = workspaceId
    ? workspaceQueryKey('leads', requireWorkspaceScope({ userId: user?.id, workspaceId }), directionId)
    : ['leads', user?.id, directionId];

  return useQuery({
    queryKey,
    enabled,
    queryFn: async ({ signal }): Promise<LeadSummary[]> => {
      if (!user) throw new Error('Необходима авторизация.');
      if (workspace.enabled) requireWorkspaceScope({ userId: user.id, workspaceId });
      let query = (getSupabaseClient() as unknown as SupabaseClient).from('leads')
        .select('id,title,status,source,score,created_at,account_id,contact_id,owner_id,notes')
        .eq('direction_id', directionId);
      if (workspaceId) query = query.eq('workspace_id', workspaceId);
      query = query.abortSignal(signal);
      const { data, error } = await query.order('created_at', { ascending: false });
      if (error) throw error;
      return (data ?? []) as LeadSummary[];
    }
  });
}

export function useSaveLead() {
  const { user } = useAuth();
  const workspace = useWorkspace();
  const workspaceId = workspace.enabled ? workspace.activeWorkspace?.workspace_id : null;
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: async ({ id, values }: { id?: string; values: LeadInput }) => {
      if (!user) throw new Error('Необходима авторизация.');
      if (workspace.enabled) requireWorkspaceScope({ userId: user.id, workspaceId });
      const client = getSupabaseClient() as unknown as SupabaseClient;
      if (id) {
        let query = client.from('leads').update(values).eq('id', id);
        if (workspaceId) query = query.eq('workspace_id', workspaceId);
        const { data, error } = await query.select('id').single();
        if (error) throw error;
        return data;
      }
      const payload = { ...values, owner_id: values.owner_id ?? user.id };
      const insertPayload = workspaceId ? withWorkspaceId(payload, workspaceId) : payload;
      const { data, error } = await client.from('leads').insert(insertPayload).select('id').single();
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['leads', user?.id] });
      await queryClient.invalidateQueries({ queryKey: ['analytics', user?.id] });
    }
  });
}
