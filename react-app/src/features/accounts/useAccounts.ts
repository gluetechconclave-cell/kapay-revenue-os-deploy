import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';

type AccountRow = Database['public']['Tables']['accounts']['Row'];
export type AccountSummary = Pick<AccountRow,
  'id' | 'name' | 'website' | 'industry' | 'company_size' | 'country' | 'city' | 'notes' | 'status'
>;
export type AccountInput = Pick<Database['public']['Tables']['accounts']['Insert'],
  'name' | 'website' | 'industry' | 'company_size' | 'country' | 'city' | 'notes' | 'status'
>;

export function useAccounts() {
  const { user } = useAuth();
  return useQuery({
    queryKey: ['accounts', user?.id],
    enabled: Boolean(user),
    queryFn: async (): Promise<AccountSummary[]> => {
      const { data, error } = await getSupabaseClient()
        .from('accounts')
        .select('id,name,website,industry,company_size,country,city,notes,status')
        .order('name', { ascending: true });
      if (error) throw error;
      return data ?? [];
    }
  });
}

export function useSaveAccount() {
  const { user } = useAuth();
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: async ({ id, values }: { id?: string; values: AccountInput }) => {
      if (!user) throw new Error('Необходима авторизация.');
      const client = getSupabaseClient();
      if (id) {
        const { data, error } = await client.from('accounts').update(values).eq('id', id).select('id').single();
        if (error) throw error;
        return data;
      }
      const { data, error } = await client.from('accounts').insert({ ...values, created_by: user.id }).select('id').single();
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['accounts', user?.id] });
    }
  });
}
