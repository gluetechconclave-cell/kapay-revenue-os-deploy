import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';

type ContactRow = Database['public']['Tables']['contacts']['Row'];
export type ContactSummary = Pick<ContactRow,
  'id' | 'full_name' | 'email' | 'phone' | 'job_title' | 'account_id' | 'notes'
>;
export type ContactInput = Pick<Database['public']['Tables']['contacts']['Insert'],
  'full_name' | 'email' | 'phone' | 'job_title' | 'account_id' | 'notes'
>;

export function useContacts() {
  const { user } = useAuth();
  return useQuery({
    queryKey: ['contacts', user?.id],
    enabled: Boolean(user),
    queryFn: async (): Promise<ContactSummary[]> => {
      const { data, error } = await getSupabaseClient()
        .from('contacts')
        .select('id,full_name,email,phone,job_title,account_id,notes')
        .order('full_name', { ascending: true });
      if (error) throw error;
      return data ?? [];
    }
  });
}

export function useSaveContact() {
  const { user } = useAuth();
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: async ({ id, values }: { id?: string; values: ContactInput }) => {
      if (!user) throw new Error('Необходима авторизация.');
      const client = getSupabaseClient();
      if (id) {
        const { data, error } = await client.from('contacts').update(values).eq('id', id).select('id').single();
        if (error) throw error;
        return data;
      }
      const { data, error } = await client.from('contacts').insert({ ...values, created_by: user.id }).select('id').single();
      if (error) throw error;
      return data;
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['contacts', user?.id] });
    }
  });
}
