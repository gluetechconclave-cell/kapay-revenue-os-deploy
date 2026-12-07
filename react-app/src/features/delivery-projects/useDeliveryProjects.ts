import { useQuery } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';

export type DeliveryProjectSummary = Pick<
  Database['public']['Tables']['delivery_projects']['Row'],
  'id' | 'name' | 'status' | 'start_date' | 'end_date' | 'account_id'
>;

export function useDeliveryProjects(directionId: string) {
  const { user } = useAuth();
  return useQuery({
    queryKey: ['delivery-projects', user?.id, directionId],
    enabled: Boolean(user && directionId),
    queryFn: async (): Promise<DeliveryProjectSummary[]> => {
      const { data, error } = await getSupabaseClient()
        .from('delivery_projects')
        .select('id,name,status,start_date,end_date,account_id')
        .eq('direction_id', directionId)
        .order('start_date', { ascending: false });
      if (error) throw error;
      return data ?? [];
    }
  });
}
