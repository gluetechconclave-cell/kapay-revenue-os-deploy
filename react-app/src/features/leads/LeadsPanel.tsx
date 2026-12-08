import { useState, type FormEvent } from 'react';
import { useAccounts } from '../accounts/useAccounts';
import { useContacts } from '../contacts/useContacts';
import { useLeads, useSaveLead, type LeadInput, type LeadSummary } from './useLeads';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import { canUseWorkspaceAction } from '../workspaces/workspaceUiAccess';

const statusLabels: Record<string, string> = { new: 'Новая', qualified: 'Квалифицирована', in_progress: 'В работе', converted: 'Конвертирована', lost: 'Потеряна' };
const emptyLead = (directionId: string): LeadInput => ({ direction_id: directionId, title: '', source: '', status: 'new', score: null, account_id: null, contact_id: null, owner_id: null, notes: null });

export default function LeadsPanel({ directionId }: { directionId: string }) {
  const { enabled: workspaceMode, operatorAssignmentReady, can } = useWorkspace();
  const canWrite = canUseWorkspaceAction(workspaceMode, can, 'sales.write');
  const canEdit = canUseWorkspaceAction(workspaceMode, can, 'sales.write', 'sales.write.assigned', operatorAssignmentReady);
  const { data: leads, isLoading, isError } = useLeads(directionId);
  const { data: accounts } = useAccounts();
  const { data: contacts } = useContacts();
  const saveLead = useSaveLead();
  const [editing, setEditing] = useState<LeadSummary | null>(null);
  const [form, setForm] = useState<LeadInput>(emptyLead(directionId));
  const [formOpen, setFormOpen] = useState(false);
  const [errorMessage, setErrorMessage] = useState('');
  const openCreate = () => { setEditing(null); setForm(emptyLead(directionId)); setErrorMessage(''); setFormOpen(true); };
  const openEdit = (lead: LeadSummary) => { setEditing(lead); setForm({ ...emptyLead(directionId), title: lead.title, status: lead.status, source: lead.source, score: lead.score, account_id: lead.account_id, contact_id: lead.contact_id, owner_id: lead.owner_id, notes: lead.notes }); setErrorMessage(''); setFormOpen(true); };
  const close = () => { setFormOpen(false); setEditing(null); setErrorMessage(''); };
  const field = (key: keyof LeadInput, value: string | number | null) => setForm((current) => ({ ...current, [key]: value }));
  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault(); if (editing ? !canEdit : !canWrite) return; setErrorMessage('');
    try {
      await saveLead.mutateAsync({ id: editing?.id, values: { ...form, direction_id: directionId, title: form.title.trim(), source: form.source?.trim() || null, notes: form.notes?.trim() || null, account_id: form.account_id || null, contact_id: form.contact_id || null } });
      close();
    } catch { setErrorMessage('Не удалось сохранить лид. Проверьте права доступа и корректность данных.'); }
  }
  return <section className="leads-panel" aria-labelledby="leads-title">
    <div className="leads-heading"><h3 id="leads-title">Лиды</h3><span>{isLoading ? 'Загрузка…' : String(leads?.length ?? 0) + ' записей'}</span>{canWrite && <button type="button" className="crm-action-button" onClick={openCreate}>Добавить лид</button>}</div>
    {isLoading && <p role="status">Загружаем лиды…</p>}
    {isError && <p role="alert">Нет доступа к лидам выбранного направления или данные временно недоступны.</p>}
    {!isLoading && !isError && !leads?.length && <p>Нет доступных лидов для выбранного направления.</p>}
    {!!leads?.length && <div className="leads-table-wrap"><table className="leads-table"><thead><tr><th>Лид</th><th>Источник</th><th>Статус</th><th>Оценка</th><th>Действия</th></tr></thead><tbody>{leads.map((lead) => <tr key={lead.id}><td className="lead-title">{lead.title}</td><td>{lead.source || '—'}</td><td><span className="lead-status">{statusLabels[lead.status] ?? lead.status}</span></td><td className="lead-score">{lead.score ?? '—'}</td><td>{canEdit && <button type="button" className="crm-text-button" onClick={() => openEdit(lead)}>Изменить</button>}</td></tr>)}</tbody></table></div>}
    {canEdit && formOpen && <div className="crm-form-card" role="dialog" aria-modal="true" aria-labelledby="lead-form-title"><h4 id="lead-form-title">{editing ? 'Редактировать лид' : 'Новый лид'}</h4><form onSubmit={submit}>
      <label>Название *<input required maxLength={200} value={form.title} onChange={(e) => field('title', e.target.value)} /></label>
      <label>Источник<input maxLength={160} value={form.source ?? ''} onChange={(e) => field('source', e.target.value)} /></label>
      <label>Компания<select value={form.account_id ?? ''} onChange={(e) => { field('account_id', e.target.value || null); field('contact_id', null); }}><option value="">Не выбрана</option>{(accounts ?? []).map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}</select></label>
      <label>Контакт<select value={form.contact_id ?? ''} onChange={(e) => field('contact_id', e.target.value || null)}><option value="">Не выбран</option>{(contacts ?? []).filter((c) => !form.account_id || c.account_id === form.account_id).map((c) => <option key={c.id} value={c.id}>{c.full_name}</option>)}</select></label>
      <label>Статус<select value={form.status ?? 'new'} onChange={(e) => field('status', e.target.value)}>{Object.entries(statusLabels).map(([value, label]) => <option key={value} value={value}>{label}</option>)}</select></label>
      <label>Оценка (0–100)<input type="number" min="0" max="100" value={form.score ?? ''} onChange={(e) => field('score', e.target.value === '' ? null : Number(e.target.value))} /></label>
      <label className="form-full">Заметки<textarea rows={3} maxLength={5000} value={form.notes ?? ''} onChange={(e) => field('notes', e.target.value)} /></label>
      {errorMessage && <p role="alert">{errorMessage}</p>}<div className="crm-form-actions"><button type="button" className="secondary-button" onClick={close}>Отмена</button><button type="submit" disabled={saveLead.isPending || !form.title.trim()}>{saveLead.isPending ? 'Сохраняем…' : 'Сохранить'}</button></div>
    </form></div>}
  </section>;
}
