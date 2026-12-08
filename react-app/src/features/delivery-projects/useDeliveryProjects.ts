import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import type { SupabaseClient } from '@supabase/supabase-js';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import { requireWorkspaceScope, withWorkspaceId, workspaceQueryKey } from '../workspaces/workspaceDataContract';

type ProjectRow=Database['public']['Tables']['delivery_projects']['Row'];
export type DeliveryProjectSummary=Pick<ProjectRow,'id'|'name'|'status'|'start_date'|'end_date'|'account_id'|'opportunity_id'|'notes'|'owner_id'>;
export type DeliveryProjectInput=Pick<Database['public']['Tables']['delivery_projects']['Insert'],'direction_id'|'account_id'|'opportunity_id'|'name'|'status'|'start_date'|'end_date'|'owner_id'|'notes'>;

export function useDeliveryProjects(directionId:string){
  const {user}=useAuth();
  const workspace=useWorkspace();
  const workspaceId=workspace.enabled?workspace.activeWorkspace?.workspace_id:null;
  const enabled=Boolean(user&&directionId&&(!workspace.enabled||workspaceId));
  const queryKey=workspaceId?workspaceQueryKey('delivery-projects',requireWorkspaceScope({userId:user?.id,workspaceId}),directionId):['delivery-projects',user?.id,directionId];
  return useQuery({queryKey,enabled,queryFn:async({signal}):Promise<DeliveryProjectSummary[]>=>{
    if(!user)throw new Error('Необходима авторизация.');
    if(workspace.enabled)requireWorkspaceScope({userId:user.id,workspaceId});
    let query=(getSupabaseClient() as unknown as SupabaseClient).from('delivery_projects')
      .select('id,name,status,start_date,end_date,account_id,opportunity_id,notes,owner_id').eq('direction_id',directionId);
    if(workspaceId)query=query.eq('workspace_id',workspaceId);
    query=query.abortSignal(signal);
    const {data,error}=await query.order('start_date',{ascending:false});
    if(error)throw error;return(data??[]) as DeliveryProjectSummary[];
  }});
}
export function useSaveDeliveryProject(){
  const {user}=useAuth();
  const workspace=useWorkspace();
  const workspaceId=workspace.enabled?workspace.activeWorkspace?.workspace_id:null;
  const qc=useQueryClient();
  return useMutation({mutationFn:async({id,values}:{id?:string;values:DeliveryProjectInput})=>{
    if(!user)throw new Error('Необходима авторизация.');
    if(workspace.enabled)requireWorkspaceScope({userId:user.id,workspaceId});
    const client=getSupabaseClient() as unknown as SupabaseClient;
    if(id){
      let query=client.from('delivery_projects').update(values).eq('id',id);
      if(workspaceId)query=query.eq('workspace_id',workspaceId);
      const {data,error}=await query.select('id').single();if(error)throw error;return data;
    }
    const payload={...values,owner_id:values.owner_id??user.id};
    const insertPayload=workspaceId?withWorkspaceId(payload,workspaceId):payload;
    const {data,error}=await client.from('delivery_projects').insert(insertPayload).select('id').single();
    if(error)throw error;return data;
  },onSuccess:async()=>{
    await qc.invalidateQueries({queryKey:['delivery-projects',user?.id]});
    await qc.invalidateQueries({queryKey:['tasks',user?.id]});
  }});
}