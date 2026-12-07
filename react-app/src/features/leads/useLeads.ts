import { useQuery } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';

export type LeadSummary = Pick<
  Database['public']['Tables']['leads']['Row'],
  'id' | 'title' | 'status' | 'source' | 'score' | 'created_at'
>;

export function useLeads(directionId: string) {
  const { user } = useAuth();

  return useQuery({
    queryKey: ['leads', user?.id, directionId],
    enabled: Boolean(user && directionId),
    queryFn: async (): Promise<LeadSummary[]> => {
      const { data, error } = await getSupabaseClient()
        .from('leads')
        .select('id,title,status,source,score,created_at')
        .eq('direction_id', directionId)
        .order('created_at', { ascending: false });

      if (error) throw error;
      return data ?? [];
    }
  });
}
