import { useState, type FormEvent } from 'react';
import { useAccounts, useSaveAccount, type AccountInput, type AccountSummary } from './useAccounts';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import { canUseWorkspaceAction } from '../workspaces/workspaceUiAccess';

const statusLabels: Record<string, string> = {
  prospect: 'Потенциальный', active: 'Активный', inactive: 'Неактивный', former: 'Бывший'
};
const emptyAccount: AccountInput = {
  name: '', website: '', industry: '', company_size: '', country: '', city: '', notes: '', status: 'prospect'
};

export default function AccountsPanel() {
  const { enabled: workspaceMode, operatorAssignmentReady, can } = useWorkspace();
  const canWrite = canUseWorkspaceAction(workspaceMode, can, 'crm.write');
  const canEdit = canUseWorkspaceAction(workspaceMode, can, 'crm.write', 'crm.write.assigned', operatorAssignmentReady);
  const { data, isLoading, isError } = useAccounts();
  const saveAccount = useSaveAccount();
  const [editing, setEditing] = useState<AccountSummary | null>(null);
  const [form, setForm] = useState<AccountInput>(emptyAccount);
  const [formOpen, setFormOpen] = useState(false);
  const [errorMessage, setErrorMessage] = useState('');

  const openCreate = () => { setEditing(null); setForm(emptyAccount); setErrorMessage(''); setFormOpen(true); };
  const openEdit = (account: AccountSummary) => {
    setEditing(account);
    setForm({ name: account.name, website: account.website ?? '', industry: account.industry ?? '', company_size: account.company_size ?? '', country: account.country ?? '', city: account.city ?? '', notes: account.notes ?? '', status: account.status });
    setErrorMessage('');
    setFormOpen(true);
  };
  const closeForm = () => { setFormOpen(false); setEditing(null); setErrorMessage(''); };
  const updateField = (field: keyof AccountInput, value: string) => setForm((current) => ({ ...current, [field]: value }));

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (editing ? !canEdit : !canWrite) return;
    setErrorMessage('');
    try {
      await saveAccount.mutateAsync({ id: editing?.id, values: {
        ...form,
        name: form.name.trim(),
        website: form.website?.trim() || null,
        industry: form.industry?.trim() || null,
        company_size: form.company_size?.trim() || null,
        country: form.country?.trim() || null,
        city: form.city?.trim() || null,
        notes: form.notes?.trim() || null
      } });
      closeForm();
    } catch {
      setErrorMessage('Не удалось сохранить компанию. Проверьте права доступа и корректность данных.');
    }
  }

  return (
    <section className="accounts-panel" aria-labelledby="accounts-title">
      <div className="accounts-heading">
        <h2 id="accounts-title">Компании CRM</h2>
        <span>{isLoading ? 'Загрузка…' : String(data?.length ?? 0) + ' записей'}</span>
        {canWrite && <button type="button" className="crm-action-button" onClick={openCreate}>Добавить компанию</button>}
      </div>
      {isLoading && <p role="status">Загружаем компании из Supabase…</p>}
      {isError && <p role="alert">Не удалось загрузить компании. Проверьте доступ и повторите попытку.</p>}
      {!isLoading && !isError && !data?.length && <p>Компаний пока нет.</p>}
      {!!data?.length && (
        <div className="accounts-table-wrap">
          <table className="accounts-table">
            <thead><tr><th scope="col">Компания</th><th scope="col">Отрасль</th><th scope="col">Размер</th><th scope="col">Статус</th><th scope="col">Действия</th></tr></thead>
            <tbody>{data.map((account) => (
              <tr key={account.id}>
                <td><div className="account-name">{account.name}</div>{(account.city || account.country) && <div className="account-location">{[account.city, account.country].filter(Boolean).join(', ')}</div>}</td>
                <td>{account.industry || '—'}</td><td>{account.company_size || '—'}</td>
                <td><span className="account-status">{statusLabels[account.status] ?? account.status}</span></td>
                <td>{canEdit && <button type="button" className="crm-text-button" onClick={() => openEdit(account)} aria-label={`Редактировать ${account.name}`}>Изменить</button>}</td>
              </tr>
            ))}</tbody>
          </table>
        </div>
      )}
      {canEdit && formOpen && (
        <div className="crm-form-card" role="dialog" aria-modal="true" aria-labelledby="account-form-title">
          <h3 id="account-form-title">{editing ? 'Редактировать компанию' : 'Новая компания'}</h3>
          <form onSubmit={submit}>
            <label>Название *<input required maxLength={200} value={form.name} onChange={(e) => updateField('name', e.target.value)} /></label>
            <label>Сайт<input type="url" maxLength={500} placeholder="https://example.com" value={form.website ?? ''} onChange={(e) => updateField('website', e.target.value)} /></label>
            <label>Отрасль<input maxLength={120} value={form.industry ?? ''} onChange={(e) => updateField('industry', e.target.value)} /></label>
            <label>Размер компании<input maxLength={80} placeholder="Например, 11-50" value={form.company_size ?? ''} onChange={(e) => updateField('company_size', e.target.value)} /></label>
            <label>Страна<input maxLength={100} value={form.country ?? ''} onChange={(e) => updateField('country', e.target.value)} /></label>
            <label>Город<input maxLength={100} value={form.city ?? ''} onChange={(e) => updateField('city', e.target.value)} /></label>
            <label>Статус<select value={form.status ?? 'prospect'} onChange={(e) => updateField('status', e.target.value)}><option value="prospect">Потенциальный</option><option value="active">Активный</option><option value="inactive">Неактивный</option><option value="former">Бывший</option></select></label>
            <label>Заметки<textarea rows={3} maxLength={5000} value={form.notes ?? ''} onChange={(e) => updateField('notes', e.target.value)} /></label>
            {errorMessage && <p role="alert">{errorMessage}</p>}
            <div className="crm-form-actions"><button type="button" className="secondary-button" onClick={closeForm}>Отмена</button><button type="submit" disabled={saveAccount.isPending || !form.name.trim()}>{saveAccount.isPending ? 'Сохраняем…' : 'Сохранить'}</button></div>
          </form>
        </div>
      )}
    </section>
  );
}
