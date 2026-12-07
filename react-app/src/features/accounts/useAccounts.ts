import { useQuery } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';

export type Account = Database['public']['Tables']['accounts']['Row'];

export function useAccounts() {
  const { user } = useAuth();

  return useQuery({
    queryKey: ['accounts', user?.id],
    enabled: Boolean(user),
    queryFn: async (): Promise<Account[]> => {
      const { data, error } = await getSupabaseClient()
        .from('accounts')
        .select('id,name,industry,company_size,country,city,status')
        .order('name', { ascending: true });

      if (error) throw error;
      return data ?? [];
    }
  });
}
