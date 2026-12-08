import { useState,type FormEvent } from 'react';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import { canUseWorkspaceAction } from '../workspaces/workspaceUiAccess';
import { useAccounts } from '../accounts/useAccounts';
import { useOpportunities } from '../opportunities/useOpportunities';
import { useDeliveryProjects,useSaveDeliveryProject,type DeliveryProjectInput,type DeliveryProjectSummary } from './useDeliveryProjects';
const statuses={planned:'Запланирован',active:'В работе',on_hold:'На паузе',completed:'Завершён',cancelled:'Отменён'};
const empty=(direction_id:string):DeliveryProjectInput=>({direction_id,account_id:'',opportunity_id:null,name:'',status:'planned',start_date:null,end_date:null,owner_id:null,notes:null});
export default function DeliveryProjectsPanel({directionId}:{directionId:string}){
 const {enabled:workspaceMode,can}=useWorkspace();const canWrite=canUseWorkspaceAction(workspaceMode,can,'operations.write');
 const {data:projects,isLoading,isError}=useDeliveryProjects(directionId),{data:accounts}=useAccounts(),{data:opportunities}=useOpportunities(directionId),save=useSaveDeliveryProject();
 const [editing,setEditing]=useState<DeliveryProjectSummary|null>(null),[form,setForm]=useState<DeliveryProjectInput>(empty(directionId)),[open,setOpen]=useState(false),[error,setError]=useState('');
 const accountNames=new Map((accounts??[]).map(a=>[a.id,a.name]));
 const showCreate=()=>{setEditing(null);setForm(empty(directionId));setError('');setOpen(true)};
 const showEdit=(p:DeliveryProjectSummary)=>{setEditing(p);setForm({...empty(directionId),account_id:p.account_id,opportunity_id:p.opportunity_id,name:p.name,status:p.status,start_date:p.start_date,end_date:p.end_date,owner_id:p.owner_id,notes:p.notes});setError('');setOpen(true)};
 const field=(key:keyof DeliveryProjectInput,value:string|null)=>setForm(v=>({...v,[key]:value}));
 async function submit(e:FormEvent){e.preventDefault();if(!canWrite)return;setError('');try{await save.mutateAsync({id:editing?.id,values:{...form,direction_id:directionId,name:form.name.trim(),account_id:form.account_id,opportunity_id:form.opportunity_id||null,start_date:form.start_date||null,end_date:form.end_date||null,notes:form.notes?.trim()||null}});setOpen(false)}catch{setError('Не удалось сохранить проект. Проверьте права и корректность данных.')}}
 return <section className="delivery-projects-panel" aria-labelledby="delivery-projects-title"><div className="operations-panel-heading"><h3 id="delivery-projects-title">Проекты исполнения</h3><span>{isLoading?'Загрузка…':String(projects?.length??0)+' записей'}</span>{canWrite&&<button type="button" className="crm-action-button" onClick={showCreate}>Добавить проект</button>}</div>
 {isLoading&&<p role="status">Загружаем проекты…</p>}{isError&&<p role="alert">Нет доступа к проектам выбранного направления или данные временно недоступны.</p>}{!isLoading&&!isError&&!projects?.length&&<p>Нет доступных проектов для выбранного направления.</p>}
 {!!projects?.length&&<div className="operations-table-wrap"><table className="operations-table"><thead><tr><th>Проект</th><th>Компания</th><th>Статус</th><th>Начало</th><th>Завершение</th><th>Действия</th></tr></thead><tbody>{projects.map(p=><tr key={p.id}><td className="operations-title">{p.name}</td><td>{accountNames.get(p.account_id)??'—'}</td><td><span className="operations-status">{statuses[p.status as keyof typeof statuses]??p.status}</span></td><td>{p.start_date??'—'}</td><td>{p.end_date??'—'}</td><td>{canWrite&&<button type="button" className="crm-text-button" onClick={()=>showEdit(p)}>Изменить</button>}</td></tr>)}</tbody></table></div>}
 {canWrite&&open&&<div className="crm-form-card" role="dialog" aria-modal="true" aria-labelledby="project-form-title"><h4 id="project-form-title">{editing?'Редактировать проект':'Новый проект'}</h4><form onSubmit={submit}>
 <label>Название *<input required maxLength={200} value={form.name} onChange={e=>field('name',e.target.value)}/></label>
 <label>Компания *<select required value={form.account_id} onChange={e=>field('account_id',e.target.value)}><option value="">Выберите компанию</option>{(accounts??[]).map(a=><option key={a.id} value={a.id}>{a.name}</option>)}</select></label>
 <label>Связанная сделка<select value={form.opportunity_id??''} onChange={e=>field('opportunity_id',e.target.value||null)}><option value="">Не выбрана</option>{(opportunities??[]).filter(o=>!form.account_id||o.account_id===form.account_id).map(o=><option key={o.id} value={o.id}>{o.title}</option>)}</select></label>
 <label>Статус<select value={form.status??'planned'} onChange={e=>field('status',e.target.value)}>{Object.entries(statuses).map(([v,l])=><option key={v} value={v}>{l}</option>)}</select></label>
 <label>Дата начала<input type="date" value={form.start_date??''} onChange={e=>field('start_date',e.target.value||null)}/></label>
 <label>Дата завершения<input type="date" min={form.start_date??undefined} value={form.end_date??''} onChange={e=>field('end_date',e.target.value||null)}/></label>
 <label className="form-full">Заметки<textarea rows={3} maxLength={5000} value={form.notes??''} onChange={e=>field('notes',e.target.value)}/></label>
 {error&&<p role="alert">{error}</p>}<div className="crm-form-actions"><button type="button" className="secondary-button" onClick={()=>setOpen(false)}>Отмена</button><button type="submit" disabled={save.isPending||!form.name.trim()||!form.account_id}>{save.isPending?'Сохраняем…':'Сохранить'}</button></div></form></div>}</section>;
}