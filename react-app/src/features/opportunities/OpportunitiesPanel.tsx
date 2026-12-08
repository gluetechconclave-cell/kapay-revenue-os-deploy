import { useState, type FormEvent } from 'react';
import { useAccounts } from '../accounts/useAccounts';
import { useContacts } from '../contacts/useContacts';
import { useOpportunities, useSaveOpportunity, type OpportunityInput, type OpportunitySummary } from './useOpportunities';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import { canUseWorkspaceAction } from '../workspaces/workspaceUiAccess';

const stageLabels: Record<string, string> = { new: 'Новая', discovery: 'Выявление потребности', proposal: 'Предложение', negotiation: 'Переговоры', won: 'Выиграна', lost: 'Проиграна' };
const emptyOpportunity = (directionId: string): OpportunityInput => ({ direction_id: directionId, account_id: '', contact_id: null, title: '', stage: 'new', amount: 0, currency: 'USD', probability: 10, expected_close_date: null, owner_id: null, notes: null });

export default function OpportunitiesPanel({ directionId }: { directionId: string }) {
  const { enabled: workspaceMode, operatorAssignmentReady, can } = useWorkspace();
  const canWrite = canUseWorkspaceAction(workspaceMode, can, 'sales.write');
  const canEdit = canUseWorkspaceAction(workspaceMode, can, 'sales.write', 'sales.write.assigned', operatorAssignmentReady);
  const { data: opportunities, isLoading, isError } = useOpportunities(directionId);
  const { data: accounts } = useAccounts();
  const { data: contacts } = useContacts();
  const saveOpportunity = useSaveOpportunity();
  const [editing, setEditing] = useState<OpportunitySummary | null>(null);
  const [form, setForm] = useState<OpportunityInput>(emptyOpportunity(directionId));
  const [formOpen, setFormOpen] = useState(false);
  const [errorMessage, setErrorMessage] = useState('');
  const accountNames = new Map((accounts ?? []).map((account) => [account.id, account.name]));
  const openCreate = () => { setEditing(null); setForm(emptyOpportunity(directionId)); setErrorMessage(''); setFormOpen(true); };
  const openEdit = (item: OpportunitySummary) => { setEditing(item); setForm({ ...emptyOpportunity(directionId), account_id: item.account_id, contact_id: item.contact_id, owner_id: item.owner_id, title: item.title, stage: item.stage, amount: Number(item.amount), currency: item.currency, probability: item.probability, expected_close_date: item.expected_close_date, notes: item.notes }); setErrorMessage(''); setFormOpen(true); };
  const close = () => { setFormOpen(false); setEditing(null); setErrorMessage(''); };
  const field = (key: keyof OpportunityInput, value: string | number | null) => setForm((current) => ({ ...current, [key]: value }));
  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault(); if (editing ? !canEdit : !canWrite) return; setErrorMessage('');
    try {
      await saveOpportunity.mutateAsync({ id: editing?.id, values: { ...form, direction_id: directionId, title: form.title.trim(), amount: Number(form.amount), probability: Number(form.probability), expected_close_date: form.expected_close_date || null, contact_id: form.contact_id || null, notes: form.notes?.trim() || null } });
      close();
    } catch { setErrorMessage('Не удалось сохранить сделку. Проверьте права доступа и корректность данных.'); }
  }
  return <section className="opportunities-panel" aria-labelledby="opportunities-title">
    <div className="opportunities-heading"><h3 id="opportunities-title">Сделки</h3><span>{isLoading ? 'Загрузка…' : String(opportunities?.length ?? 0) + ' записей'}</span>{canWrite && <button type="button" className="crm-action-button" onClick={openCreate}>Добавить сделку</button>}</div>
    {isLoading && <p role="status">Загружаем сделки…</p>}
    {isError && <p role="alert">Нет доступа к сделкам выбранного направления или данные временно недоступны.</p>}
    {!isLoading && !isError && !opportunities?.length && <p>Нет доступных сделок для выбранного направления.</p>}
    {!!opportunities?.length && <div className="opportunities-table-wrap"><table className="opportunities-table"><thead><tr><th>Сделка</th><th>Компания</th><th>Сумма</th><th>Этап</th><th>Вероятность</th><th>Закрытие</th><th>Действия</th></tr></thead><tbody>{opportunities.map((item) => <tr key={item.id}><td className="opportunity-title">{item.title}</td><td>{accountNames.get(item.account_id) ?? '—'}</td><td className="opportunity-amount">{new Intl.NumberFormat('ru-RU', { maximumFractionDigits: 2 }).format(Number(item.amount))} {item.currency}</td><td><span className="opportunity-stage">{stageLabels[item.stage] ?? item.stage}</span></td><td>{item.probability}%</td><td>{item.expected_close_date ?? '—'}</td><td>{canEdit && <button type="button" className="crm-text-button" onClick={() => openEdit(item)}>Изменить</button>}</td></tr>)}</tbody></table></div>}
    {canEdit && formOpen && <div className="crm-form-card" role="dialog" aria-modal="true" aria-labelledby="opportunity-form-title"><h4 id="opportunity-form-title">{editing ? 'Редактировать сделку' : 'Новая сделка'}</h4><form onSubmit={submit}>
      <label>Название *<input required maxLength={200} value={form.title} onChange={(e) => field('title', e.target.value)} /></label>
      <label>Компания *<select required value={form.account_id} onChange={(e) => { field('account_id', e.target.value); field('contact_id', null); }}><option value="">Выберите компанию</option>{(accounts ?? []).map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}</select></label>
      <label>Контакт<select value={form.contact_id ?? ''} onChange={(e) => field('contact_id', e.target.value || null)}><option value="">Не выбран</option>{(contacts ?? []).filter((c) => !form.account_id || c.account_id === form.account_id).map((c) => <option key={c.id} value={c.id}>{c.full_name}</option>)}</select></label>
      <label>Этап<select value={form.stage} onChange={(e) => field('stage', e.target.value)}>{Object.entries(stageLabels).map(([value, label]) => <option key={value} value={value}>{label}</option>)}</select></label>
      <label>Сумма *<input required type="number" min="0" step="0.01" value={form.amount} onChange={(e) => field('amount', Number(e.target.value))} /></label>
      <label>Валюта<input required minLength={3} maxLength={3} value={form.currency} onChange={(e) => field('currency', e.target.value.toUpperCase())} /></label>
      <label>Вероятность (%)<input type="number" min="0" max="100" value={form.probability} onChange={(e) => field('probability', Number(e.target.value))} /></label>
      <label>Плановая дата закрытия<input type="date" value={form.expected_close_date ?? ''} onChange={(e) => field('expected_close_date', e.target.value || null)} /></label>
      <label className="form-full">Заметки<textarea rows={3} maxLength={5000} value={form.notes ?? ''} onChange={(e) => field('notes', e.target.value)} /></label>
      {errorMessage && <p role="alert">{errorMessage}</p>}<div className="crm-form-actions"><button type="button" className="secondary-button" onClick={close}>Отмена</button><button type="submit" disabled={saveOpportunity.isPending || !form.title.trim() || !form.account_id}>{saveOpportunity.isPending ? 'Сохраняем…' : 'Сохранить'}</button></div>
    </form></div>}
  </section>;
}
