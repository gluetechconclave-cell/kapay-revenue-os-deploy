import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';

type LeadRow = Database['public']['Tables']['leads']['Row'];
export type LeadSummary = Pick<LeadRow, 'id' | 'title' | 'status' | 'source' | 'score' | 'created_at' | 'account_id' | 'contact_id' | 'owner_id' | 'notes'>;
export type LeadInput = Pick<Database['public']['Tables']['leads']['Insert'], 'direction_id' | 'title' | 'account_id' | 'contact_id' | 'source' | 'status' | 'score' | 'owner_id' | 'notes'>;

export function useLeads(directionId: string) {
  const { user } = useAuth();
  return useQuery({
    queryKey: ['leads', user?.id, directionId], enabled: Boolean(user && directionId),
    queryFn: async (): Promise<LeadSummary[]> => {
      const { data, error } = await getSupabaseClient().from('leads')
        .select('id,title,status,source,score,created_at,account_id,contact_id,owner_id,notes')
        .eq('direction_id', directionId).order('created_at', { ascending: false });
      if (error) throw error;
      return data ?? [];
    }
  });
}

export function useSaveLead() {
  const { user } = useAuth();
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: async ({ id, values }: { id?: string; values: LeadInput }) => {
      if (!user) throw new Error('Необходима авторизация.');
      const client = getSupabaseClient();
      if (id) {
        const { data, error } = await client.from('leads').update(values).eq('id', id).select('id').single();
        if (error) throw error;
        return data;
      }
      const { data, error } = await client.from('leads').insert({ ...values, owner_id: values.owner_id ?? user.id }).select('id').single();
      if (error) throw error;
      return data;
    },
    onSuccess: async (_data, variables) => {
      await queryClient.invalidateQueries({ queryKey: ['leads', user?.id, variables.values.direction_id] });
      await queryClient.invalidateQueries({ queryKey: ['analytics', user?.id] });
    }
  });
}
