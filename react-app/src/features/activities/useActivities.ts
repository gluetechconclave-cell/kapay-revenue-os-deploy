import { useQuery } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';

export type ActivitySummary = Pick<
  Database['public']['Tables']['activities']['Row'],
  'id' | 'activity_type' | 'subject' | 'details' | 'occurred_at' | 'account_id'
>;

export function useActivities(directionId: string) {
  const { user } = useAuth();
  return useQuery({
    queryKey: ['activities', user?.id, directionId],
    enabled: Boolean(user && directionId),
    queryFn: async (): Promise<ActivitySummary[]> => {
      const { data, error } = await getSupabaseClient()
        .from('activities')
        .select('id,activity_type,subject,details,occurred_at,account_id')
        .eq('direction_id', directionId)
        .order('occurred_at', { ascending: false });
      if (error) throw error;
      return data ?? [];
    }
  });
}
