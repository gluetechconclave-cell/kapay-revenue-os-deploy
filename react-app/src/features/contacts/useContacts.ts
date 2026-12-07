import { useQuery } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';

export type ContactSummary = Pick<
  Database['public']['Tables']['contacts']['Row'],
  'id' | 'full_name' | 'email' | 'phone' | 'job_title' | 'account_id'
>;

export function useContacts() {
  const { user } = useAuth();

  return useQuery({
    queryKey: ['contacts', user?.id],
    enabled: Boolean(user),
    queryFn: async (): Promise<ContactSummary[]> => {
      const { data, error } = await getSupabaseClient()
        .from('contacts')
        .select('id,full_name,email,phone,job_title,account_id')
        .order('full_name', { ascending: true });

      if (error) throw error;
      return data ?? [];
    }
  });
}
