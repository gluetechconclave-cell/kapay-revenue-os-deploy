import { useQuery } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';

export type Direction = Database['public']['Tables']['directions']['Row'];

export function useDirections() {
  const { user } = useAuth();

  return useQuery({
    queryKey: ['directions', user?.id],
    enabled: Boolean(user),
    queryFn: async (): Promise<Direction[]> => {
      const { data, error } = await getSupabaseClient()
        .from('directions')
        .select('*')
        .eq('is_active', true)
        .order('sort_order', { ascending: true });

      if (error) throw error;
      return data ?? [];
    }
  });
}
