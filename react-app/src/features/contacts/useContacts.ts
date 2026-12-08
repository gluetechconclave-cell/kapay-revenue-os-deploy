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
  const enabled = Boolean(user && (!workspace.enabled || workspaceId));
  const queryKey = workspaceId
    ? workspaceQueryKey('contacts', requireWorkspaceScope({ userId: user?.id, workspaceId }))
    : ['contacts', user?.id];

  return useQuery({
    queryKey,
    enabled,
    queryFn: async ({ signal }): Promise<ContactSummary[]> => {
      if (!user) throw new Error('Необходима авторизация.');
      if (workspace.enabled) {
        requireWorkspaceScope({ userId: user.id, workspaceId });
      }
      let query = (getSupabaseClient() as unknown as SupabaseClient)
        .from('contacts')
        .select('id,full_name,email,phone,job_title,account_id,notes');
      if (workspaceId) query = query.eq('workspace_id', workspaceId);
      query = query.abortSignal(signal);
      const { data, error } = await query.order('full_name', { ascending: true });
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
      if (!user) throw new Error('Необходима авторизация.');
      if (workspace.enabled) {
        requireWorkspaceScope({ userId: user.id, workspaceId });
      }
      const client = getSupabaseClient() as unknown as SupabaseClient;
      if (id) {
        let query = client.from('contacts').update(values).eq('id', id);
        if (workspaceId) query = query.eq('workspace_id', workspaceId);
        const { data, error } = await query.select('id').single();
        if (error) throw error;
        return data;
      }
      const payload = { ...values, created_by: user.id };
      const insertPayload = workspaceId ? withWorkspaceId(payload, workspaceId) : payload;
      const { data, error } = await client.from('contacts').insert(insertPayload).select('id').single();
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['contacts', user?.id] });
    }
  });
}
