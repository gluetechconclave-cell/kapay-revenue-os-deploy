import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';

type OpportunityRow = Database['public']['Tables']['opportunities']['Row'];
export type OpportunitySummary = Pick<OpportunityRow, 'id' | 'title' | 'stage' | 'amount' | 'currency' | 'probability' | 'expected_close_date' | 'account_id' | 'contact_id' | 'owner_id' | 'notes'>;
export type OpportunityInput = Pick<Database['public']['Tables']['opportunities']['Insert'], 'direction_id' | 'account_id' | 'contact_id' | 'title' | 'stage' | 'amount' | 'currency' | 'probability' | 'expected_close_date' | 'owner_id' | 'notes'>;

export function useOpportunities(directionId: string) {
  const { user } = useAuth();
  return useQuery({
    queryKey: ['opportunities', user?.id, directionId], enabled: Boolean(user && directionId),
    queryFn: async (): Promise<OpportunitySummary[]> => {
      const { data, error } = await getSupabaseClient().from('opportunities')
        .select('id,title,stage,amount,currency,probability,expected_close_date,account_id,contact_id,owner_id,notes')
        .eq('direction_id', directionId).order('expected_close_date', { ascending: true });
      if (error) throw error;
      return data ?? [];
    }
  });
}

export function useSaveOpportunity() {
  const { user } = useAuth();
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: async ({ id, values }: { id?: string; values: OpportunityInput }) => {
      if (!user) throw new Error('Необходима авторизация.');
      const client = getSupabaseClient();
      if (id) {
        const { data, error } = await client.from('opportunities').update(values).eq('id', id).select('id').single();
        if (error) throw error;
        return data;
      }
      const { data, error } = await client.from('opportunities').insert({ ...values, owner_id: values.owner_id ?? user.id }).select('id').single();
      if (error) throw error;
      return data;
    },
    onSuccess: async (_data, variables) => {
      await queryClient.invalidateQueries({ queryKey: ['opportunities', user?.id, variables.values.direction_id] });
      await queryClient.invalidateQueries({ queryKey: ['analytics', user?.id] });
    }
  });
}
