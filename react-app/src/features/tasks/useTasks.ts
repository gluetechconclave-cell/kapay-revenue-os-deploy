import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import type { SupabaseClient } from '@supabase/supabase-js';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import { requireWorkspaceScope, withWorkspaceId, workspaceQueryKey } from '../workspaces/workspaceDataContract';

type TaskRow = Database['public']['Tables']['tasks']['Row'];
export type TaskSummary = Pick<TaskRow,'id'|'title'|'status'|'priority'|'due_at'|'account_id'|'opportunity_id'|'description'|'assigned_to'>;
export type TaskInput = Pick<Database['public']['Tables']['tasks']['Insert'],'direction_id'|'title'|'description'|'status'|'priority'|'due_at'|'account_id'|'opportunity_id'|'assigned_to'>;

export function useTasks(directionId:string){
  const {user}=useAuth();
  const workspace=useWorkspace();
  const workspaceId=workspace.enabled?workspace.activeWorkspace?.workspace_id:null;
  const enabled=Boolean(user&&directionId&&(!workspace.enabled||workspaceId));
  const queryKey=workspaceId?workspaceQueryKey('tasks',requireWorkspaceScope({userId:user?.id,workspaceId}),directionId):['tasks',user?.id,directionId];
  return useQuery({queryKey,enabled,queryFn:async({signal}):Promise<TaskSummary[]>=>{
    if(!user)throw new Error('Необходима авторизация.');
    if(workspace.enabled)requireWorkspaceScope({userId:user.id,workspaceId});
    let query=(getSupabaseClient() as unknown as SupabaseClient).from('tasks')
      .select('id,title,status,priority,due_at,account_id,opportunity_id,description,assigned_to').eq('direction_id',directionId);
    if(workspaceId)query=query.eq('workspace_id',workspaceId);
    query=query.abortSignal(signal);
    const {data,error}=await query.order('due_at',{ascending:true,nullsFirst:false});
    if(error)throw error;return(data??[]) as TaskSummary[];
  }});
}
export function useSaveTask(){
  const {user}=useAuth();
  const workspace=useWorkspace();
  const workspaceId=workspace.enabled?workspace.activeWorkspace?.workspace_id:null;
  const qc=useQueryClient();
  return useMutation({mutationFn:async({id,values}:{id?:string;values:TaskInput})=>{
    if(!user)throw new Error('Необходима авторизация.');
    if(workspace.enabled)requireWorkspaceScope({userId:user.id,workspaceId});
    const client=getSupabaseClient() as unknown as SupabaseClient;
    if(id){
      let query=client.from('tasks').update(values).eq('id',id);
      if(workspaceId)query=query.eq('workspace_id',workspaceId);
      const {data,error}=await query.select('id').single();if(error)throw error;return data;
    }
    const payload={...values,created_by:user.id};
    const insertPayload=workspaceId?withWorkspaceId(payload,workspaceId):payload;
    const {data,error}=await client.from('tasks').insert(insertPayload).select('id').single();
    if(error)throw error;return data;
  },onSuccess:async()=>{
    await qc.invalidateQueries({queryKey:['tasks',user?.id]});
    await qc.invalidateQueries({queryKey:['analytics',user?.id]});
  }});
}