import { useQuery } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';

export type OpportunitySummary = Pick<
  Database['public']['Tables']['opportunities']['Row'],
  'id' | 'title' | 'stage' | 'amount' | 'currency' | 'probability' | 'expected_close_date' | 'account_id'
>;

export function useOpportunities(directionId: string) {
  const { user } = useAuth();
  return useQuery({
    queryKey: ['opportunities', user?.id, directionId],
    enabled: Boolean(user && directionId),
    queryFn: async (): Promise<OpportunitySummary[]> => {
      const { data, error } = await getSupabaseClient()
        .from('opportunities')
        .select('id,title,stage,amount,currency,probability,expected_close_date,account_id')
        .eq('direction_id', directionId)
        .order('expected_close_date', { ascending: true });
      if (error) throw error;
      return data ?? [];
    }
  });
}
