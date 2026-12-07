import { useQuery } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';

export type AccountSummary = Pick<
  Database['public']['Tables']['accounts']['Row'],
  'id' | 'name' | 'industry' | 'company_size' | 'country' | 'city' | 'status'
>;

export function useAccounts() {
  const { user } = useAuth();

  return useQuery({
    queryKey: ['accounts', user?.id],
    enabled: Boolean(user),
    queryFn: async (): Promise<AccountSummary[]> => {
      const { data, error } = await getSupabaseClient()
        .from('accounts')
        .select('id,name,industry,company_size,country,city,status')
        .order('name', { ascending: true });

      if (error) throw error;
      return data ?? [];
    }
  });
}
