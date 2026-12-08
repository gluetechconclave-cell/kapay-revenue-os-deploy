import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import type { SupabaseClient } from '@supabase/supabase-js';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import { requireWorkspaceScope, withWorkspaceId, workspaceQueryKey } from '../workspaces/workspaceDataContract';

type ActivityRow=Database['public']['Tables']['activities']['Row'];
export type ActivitySummary=Pick<ActivityRow,'id'|'activity_type'|'subject'|'details'|'occurred_at'|'account_id'|'contact_id'|'opportunity_id'>;
export type ActivityInput=Pick<Database['public']['Tables']['activities']['Insert'],'direction_id'|'account_id'|'contact_id'|'opportunity_id'|'activity_type'|'subject'|'details'|'occurred_at'>;

export function useActivities(directionId:string){
  const {user}=useAuth();
  const workspace=useWorkspace();
  const workspaceId=workspace.enabled?workspace.activeWorkspace?.workspace_id:null;
  const enabled=Boolean(user&&directionId&&(!workspace.enabled||workspaceId));
  const queryKey=workspaceId?workspaceQueryKey('activities',requireWorkspaceScope({userId:user?.id,workspaceId}),directionId):['activities',user?.id,directionId];
  return useQuery({queryKey,enabled,queryFn:async({signal}):Promise<ActivitySummary[]>=>{
    if(!user)throw new Error('Необходима авторизация.');
    if(workspace.enabled)requireWorkspaceScope({userId:user.id,workspaceId});
    let query=(getSupabaseClient() as unknown as SupabaseClient).from('activities')
      .select('id,activity_type,subject,details,occurred_at,account_id,contact_id,opportunity_id').eq('direction_id',directionId);
    if(workspaceId)query=query.eq('workspace_id',workspaceId);
    query=query.abortSignal(signal);
    const {data,error}=await query.order('occurred_at',{ascending:false});
    if(error)throw error;return(data??[]) as ActivitySummary[];
  }});
}
export function useSaveActivity(){
  const {user}=useAuth();
  const workspace=useWorkspace();
  const workspaceId=workspace.enabled?workspace.activeWorkspace?.workspace_id:null;
  const qc=useQueryClient();
  return useMutation({mutationFn:async({id,values}:{id?:string;values:ActivityInput})=>{
    if(!user)throw new Error('Необходима авторизация.');
    if(workspace.enabled)requireWorkspaceScope({userId:user.id,workspaceId});
    const client=getSupabaseClient() as unknown as SupabaseClient;
    if(id){
      let query=client.from('activities').update(values).eq('id',id);
      if(workspaceId)query=query.eq('workspace_id',workspaceId);
      const {data,error}=await query.select('id').single();if(error)throw error;return data;
    }
    const payload={...values,created_by:user.id};
    const insertPayload=workspaceId?withWorkspaceId(payload,workspaceId):payload;
    const {data,error}=await client.from('activities').insert(insertPayload).select('id').single();
    if(error)throw error;return data;
  },onSuccess:async()=>{
    await qc.invalidateQueries({queryKey:['activities',user?.id]});
  }});
}