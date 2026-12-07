import { useQuery } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';

export type TaskSummary = Pick<
  Database['public']['Tables']['tasks']['Row'],
  'id' | 'title' | 'status' | 'priority' | 'due_at' | 'account_id'
>;

export function useTasks(directionId: string) {
  const { user } = useAuth();
  return useQuery({
    queryKey: ['tasks', user?.id, directionId],
    enabled: Boolean(user && directionId),
    queryFn: async (): Promise<TaskSummary[]> => {
      const { data, error } = await getSupabaseClient()
        .from('tasks')
        .select('id,title,status,priority,due_at,account_id')
        .eq('direction_id', directionId)
        .order('due_at', { ascending: true, nullsFirst: false });
      if (error) throw error;
      return data ?? [];
    }
  });
}
