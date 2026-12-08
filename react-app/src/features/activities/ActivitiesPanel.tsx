import { safeErrorMessage } from '../../shared/safeErrorMessage';
import { useState,type FormEvent } from 'react';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import { canUseWorkspaceAction } from '../workspaces/workspaceUiAccess';
import { useAccounts } from '../accounts/useAccounts';
import { useContacts } from '../contacts/useContacts';
import { useOpportunities } from '../opportunities/useOpportunities';
import { useActivities,useSaveActivity,type ActivityInput,type ActivitySummary } from './useActivities';
const types={call:'Звонок',email:'Электронная почта',meeting:'Встреча',message:'Сообщение',note:'Заметка',other:'Другое'};
const empty=(direction_id:string):ActivityInput=>({direction_id,activity_type:'note',subject:'',details:null,occurred_at:new Date().toISOString(),account_id:null,contact_id:null,opportunity_id:null});
const local=(v:string|undefined)=>new Date(v??new Date().toISOString()).toISOString().slice(0,16);
export default function ActivitiesPanel({directionId}:{directionId:string}){
 const {enabled:workspaceMode,can}=useWorkspace();const canWrite=canUseWorkspaceAction(workspaceMode,can,'operations.write');
 const {data:activities,isLoading,isError}=useActivities(directionId),{data:accounts}=useAccounts(),{data:contacts}=useContacts(),{data:opportunities}=useOpportunities(directionId),save=useSaveActivity();
 const [editing,setEditing]=useState<ActivitySummary|null>(null),[form,setForm]=useState<ActivityInput>(empty(directionId)),[open,setOpen]=useState(false),[error,setError]=useState('');
 const accountNames=new Map((accounts??[]).map(a=>[a.id,a.name]));
 const showCreate=()=>{setEditing(null);setForm(empty(directionId));setError('');setOpen(true)};
 const showEdit=(a:ActivitySummary)=>{setEditing(a);setForm({...empty(directionId),activity_type:a.activity_type,subject:a.subject,details:a.details,occurred_at:a.occurred_at,account_id:a.account_id,contact_id:a.contact_id,opportunity_id:a.opportunity_id});setError('');setOpen(true)};
 const field=(key:keyof ActivityInput,value:string|null)=>setForm(v=>({...v,[key]:value}));
 async function submit(e:FormEvent){e.preventDefault();if(!canWrite)return;setError('');try{await save.mutateAsync({id:editing?.id,values:{...form,direction_id:directionId,subject:form.subject.trim(),details:form.details?.trim()||null,occurred_at:new Date(form.occurred_at??new Date().toISOString()).toISOString(),account_id:form.account_id||null,contact_id:form.contact_id||null,opportunity_id:form.opportunity_id||null}});setOpen(false)}catch(error){setError(safeErrorMessage(error,'Не удалось сохранить активность. Проверьте права и корректность данных.'))}}
 return <section className="activities-panel" aria-labelledby="activities-title"><div className="operations-panel-heading"><h3 id="activities-title">История активности</h3><span>{isLoading?'Загрузка…':String(activities?.length??0)+' записей'}</span>{canWrite&&<button type="button" className="crm-action-button" onClick={showCreate}>Добавить активность</button>}</div>
 {isLoading&&<p role="status">Загружаем историю активности…</p>}{isError&&<p role="alert">Нет доступа к активности выбранного направления или данные временно недоступны.</p>}{!isLoading&&!isError&&!activities?.length&&<p>Нет доступной активности для выбранного направления.</p>}
 {!!activities?.length&&<ol className="activities-list">{activities.map(a=><li key={a.id}><div className="activity-meta"><span className="activity-type">{types[a.activity_type as keyof typeof types]??a.activity_type}</span><time dateTime={a.occurred_at}>{new Date(a.occurred_at).toLocaleString('ru-RU')}</time></div><strong>{a.subject}</strong>{a.details&&<p>{a.details}</p>}{a.account_id&&<span className="activity-account">{accountNames.get(a.account_id)??'Компания недоступна'}</span>}{canWrite&&<button type="button" className="crm-text-button" onClick={()=>showEdit(a)}>Изменить</button>}</li>)}</ol>}
 {canWrite&&open&&<div className="crm-form-card" role="dialog" aria-modal="true" aria-labelledby="activity-form-title"><h4 id="activity-form-title">{editing?'Редактировать активность':'Новая активность'}</h4><form onSubmit={submit}>
 <label>Тип<select value={form.activity_type} onChange={e=>field('activity_type',e.target.value)}>{Object.entries(types).map(([v,l])=><option key={v} value={v}>{l}</option>)}</select></label>
 <label>Дата и время<input type="datetime-local" required value={local(form.occurred_at)} onChange={e=>field('occurred_at',new Date(e.target.value).toISOString())}/></label>
 <label className="form-full">Тема *<input required maxLength={200} value={form.subject} onChange={e=>field('subject',e.target.value)}/></label>
 <label>Компания<select value={form.account_id??''} onChange={e=>{field('account_id',e.target.value||null);field('contact_id',null)}}><option value="">Не выбрана</option>{(accounts??[]).map(a=><option key={a.id} value={a.id}>{a.name}</option>)}</select></label>
 <label>Контакт<select value={form.contact_id??''} onChange={e=>field('contact_id',e.target.value||null)}><option value="">Не выбран</option>{(contacts??[]).filter(c=>!form.account_id||c.account_id===form.account_id).map(c=><option key={c.id} value={c.id}>{c.full_name}</option>)}</select></label>
 <label>Сделка<select value={form.opportunity_id??''} onChange={e=>field('opportunity_id',e.target.value||null)}><option value="">Не выбрана</option>{(opportunities??[]).map(o=><option key={o.id} value={o.id}>{o.title}</option>)}</select></label>
 <label className="form-full">Детали<textarea rows={3} maxLength={5000} value={form.details??''} onChange={e=>field('details',e.target.value)}/></label>
 {error&&<p role="alert">{error}</p>}<div className="crm-form-actions"><button type="button" className="secondary-button" onClick={()=>setOpen(false)}>Отмена</button><button type="submit" disabled={save.isPending||!form.subject.trim()}>{save.isPending?'Сохраняем…':'Сохранить'}</button></div></form></div>}</section>;
}