import { useState,type FormEvent } from 'react';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import { canUseWorkspaceAction } from '../workspaces/workspaceUiAccess';
import { useAccounts } from '../accounts/useAccounts';
import { useOpportunities } from '../opportunities/useOpportunities';
import { useTasks,useSaveTask,type TaskInput,type TaskSummary } from './useTasks';
const statuses={todo:'К выполнению',in_progress:'В работе',done:'Выполнена',cancelled:'Отменена'};
const priorities={low:'Низкий',normal:'Обычный',high:'Высокий',urgent:'Срочно'};
const empty=(direction_id:string):TaskInput=>({direction_id,title:'',description:null,status:'todo',priority:'normal',due_at:null,account_id:null,opportunity_id:null,assigned_to:null});
const localDate=(value:string|null)=>value?new Date(value).toISOString().slice(0,16):'';
export default function TasksPanel({directionId}:{directionId:string}){
 const {enabled:workspaceMode,can}=useWorkspace();const canWrite=canUseWorkspaceAction(workspaceMode,can,'operations.write');
 const {data:tasks,isLoading,isError}=useTasks(directionId),{data:accounts}=useAccounts(),{data:opportunities}=useOpportunities(directionId),save=useSaveTask();
 const [editing,setEditing]=useState<TaskSummary|null>(null),[form,setForm]=useState<TaskInput>(empty(directionId)),[open,setOpen]=useState(false),[error,setError]=useState('');
 const accountNames=new Map((accounts??[]).map(a=>[a.id,a.name]));
 const showCreate=()=>{setEditing(null);setForm(empty(directionId));setError('');setOpen(true)};
 const showEdit=(t:TaskSummary)=>{setEditing(t);setForm({...empty(directionId),title:t.title,description:t.description,status:t.status,priority:t.priority,due_at:t.due_at,account_id:t.account_id,opportunity_id:t.opportunity_id,assigned_to:t.assigned_to});setError('');setOpen(true)};
 const field=(key:keyof TaskInput,value:string|null)=>setForm(v=>({...v,[key]:value}));
 async function submit(e:FormEvent){e.preventDefault();if(!canWrite)return;setError('');try{await save.mutateAsync({id:editing?.id,values:{...form,direction_id:directionId,title:form.title.trim(),description:form.description?.trim()||null,due_at:form.due_at||null,account_id:form.account_id||null,opportunity_id:form.opportunity_id||null}});setOpen(false)}catch{setError('Не удалось сохранить задачу. Проверьте права и корректность данных.')}}
 return <section className="tasks-panel" aria-labelledby="tasks-title"><div className="operations-panel-heading"><h3 id="tasks-title">Задачи</h3><span>{isLoading?'Загрузка…':String(tasks?.length??0)+' записей'}</span>{canWrite&&<button type="button" className="crm-action-button" onClick={showCreate}>Добавить задачу</button>}</div>
 {isLoading&&<p role="status">Загружаем задачи…</p>}{isError&&<p role="alert">Нет доступа к задачам выбранного направления или данные временно недоступны.</p>}{!isLoading&&!isError&&!tasks?.length&&<p>Нет доступных задач для выбранного направления.</p>}
 {!!tasks?.length&&<div className="operations-table-wrap"><table className="operations-table"><thead><tr><th>Задача</th><th>Компания</th><th>Приоритет</th><th>Статус</th><th>Срок</th><th>Действия</th></tr></thead><tbody>{tasks.map(t=><tr key={t.id}><td className="operations-title">{t.title}</td><td>{t.account_id?accountNames.get(t.account_id)??'—':'—'}</td><td>{priorities[t.priority as keyof typeof priorities]??t.priority}</td><td><span className="operations-status">{statuses[t.status as keyof typeof statuses]??t.status}</span></td><td>{t.due_at?new Date(t.due_at).toLocaleDateString('ru-RU'):'—'}</td><td>{canWrite&&<button type="button" className="crm-text-button" onClick={()=>showEdit(t)}>Изменить</button>}</td></tr>)}</tbody></table></div>}
 {canWrite&&open&&<div className="crm-form-card" role="dialog" aria-modal="true" aria-labelledby="task-form-title"><h4 id="task-form-title">{editing?'Редактировать задачу':'Новая задача'}</h4><form onSubmit={submit}>
 <label>Название *<input required maxLength={200} value={form.title} onChange={e=>field('title',e.target.value)}/></label>
 <label>Статус<select value={form.status??'todo'} onChange={e=>field('status',e.target.value)}>{Object.entries(statuses).map(([v,l])=><option key={v} value={v}>{l}</option>)}</select></label>
 <label>Приоритет<select value={form.priority??'normal'} onChange={e=>field('priority',e.target.value)}>{Object.entries(priorities).map(([v,l])=><option key={v} value={v}>{l}</option>)}</select></label>
 <label>Срок<input type="datetime-local" value={localDate(form.due_at??null)} onChange={e=>field('due_at',e.target.value?new Date(e.target.value).toISOString():null)}/></label>
 <label>Компания<select value={form.account_id??''} onChange={e=>field('account_id',e.target.value||null)}><option value="">Не выбрана</option>{(accounts??[]).map(a=><option key={a.id} value={a.id}>{a.name}</option>)}</select></label>
 <label>Сделка<select value={form.opportunity_id??''} onChange={e=>field('opportunity_id',e.target.value||null)}><option value="">Не выбрана</option>{(opportunities??[]).map(o=><option key={o.id} value={o.id}>{o.title}</option>)}</select></label>
 <label className="form-full">Описание<textarea rows={3} maxLength={5000} value={form.description??''} onChange={e=>field('description',e.target.value)}/></label>
 {error&&<p role="alert">{error}</p>}<div className="crm-form-actions"><button type="button" className="secondary-button" onClick={()=>setOpen(false)}>Отмена</button><button type="submit" disabled={save.isPending||!form.title.trim()}>{save.isPending?'Сохраняем…':'Сохранить'}</button></div></form></div>}</section>;
}