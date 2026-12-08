import { useState, type FormEvent } from 'react';
import { useAccounts } from '../accounts/useAccounts';
import { useContacts, useSaveContact, type ContactInput, type ContactSummary } from './useContacts';
import { useWorkspace } from '../workspaces/WorkspaceProvider';

const emptyContact: ContactInput = { full_name: '', email: '', phone: '', job_title: '', account_id: null, notes: '' };

export default function ContactsPanel() {
  const workspace = useWorkspace();
  const { data: contacts, isLoading, isError } = useContacts();
  const { data: accounts, isLoading: accountsLoading } = useAccounts();
  const saveContact = useSaveContact();
  const accountNames = new Map((accounts ?? []).map((account) => [account.id, account.name]));
  const [editing, setEditing] = useState<ContactSummary | null>(null);
  const [form, setForm] = useState<ContactInput>(emptyContact);
  const [formOpen, setFormOpen] = useState(false);
  const [errorMessage, setErrorMessage] = useState('');

  const contactPiiRoleAllowed = ['owner', 'admin', 'manager', 'operator'].includes(
    workspace.activeWorkspace?.role ?? ''
  );
  if (!workspace.enabled || !workspace.tenantDataReady) {
    return (
      <section className="contacts-panel" aria-labelledby="contacts-title">
        <h2 id="contacts-title">Контакты CRM</h2>
        <p role="status">Доступ к контактам закрыт до завершения изоляции CRM и проверки RLS.</p>
      </section>
    );
  }
  if (!contactPiiRoleAllowed) {
    return (
      <section className="contacts-panel" aria-labelledby="contacts-title">
        <h2 id="contacts-title">Контакты CRM</h2>
        <p role="status">Доступ к персональным данным контактов для этой роли не предоставлен.</p>
      </section>
    );
  }

  const openCreate = () => { setEditing(null); setForm(emptyContact); setErrorMessage(''); setFormOpen(true); };
  const openEdit = (contact: ContactSummary) => {
    setEditing(contact);
    setForm({ full_name: contact.full_name, email: contact.email ?? '', phone: contact.phone ?? '', job_title: contact.job_title ?? '', account_id: contact.account_id, notes: contact.notes ?? '' });
    setErrorMessage('');
    setFormOpen(true);
  };
  const closeForm = () => { setFormOpen(false); setEditing(null); setErrorMessage(''); };
  const updateField = (field: keyof ContactInput, value: string | null) => setForm((current) => ({ ...current, [field]: value }));

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setErrorMessage('');
    try {
      await saveContact.mutateAsync({ id: editing?.id, values: {
        ...form,
        full_name: form.full_name.trim(),
        email: form.email?.trim() || null,
        phone: form.phone?.trim() || null,
        job_title: form.job_title?.trim() || null,
        account_id: form.account_id || null,
        notes: form.notes?.trim() || null
      } });
      closeForm();
    } catch {
      setErrorMessage('Не удалось сохранить контакт. Проверьте права доступа и корректность данных.');
    }
  }

  return (
    <section className="contacts-panel" aria-labelledby="contacts-title">
      <div className="contacts-heading">
        <h2 id="contacts-title">Контакты CRM</h2>
        <span>{isLoading ? 'Загрузка…' : String(contacts?.length ?? 0) + ' записей'}</span>
        <button type="button" className="crm-action-button" onClick={openCreate}>Добавить контакт</button>
      </div>
      {isLoading && <p role="status">Загружаем контакты из Supabase…</p>}
      {isError && <p role="alert">Не удалось загрузить контакты. Проверьте доступ и повторите попытку.</p>}
      {!isLoading && !isError && !contacts?.length && <p>Контактов пока нет.</p>}
      {!!contacts?.length && (
        <ul className="contacts-list">{contacts.map((contact) => (
          <li key={contact.id}>
            <div><div className="contact-name">{contact.full_name}</div>{contact.job_title && <div className="contact-role">{contact.job_title}</div>}</div>
            <div className="contact-details">{contact.email && <span>{contact.email}</span>}{contact.phone && <span>{contact.phone}</span>}</div>
            <div className="contact-company">{contact.account_id ? accountNames.get(contact.account_id) ?? (accountsLoading ? 'Загрузка компании…' : 'Компания недоступна') : 'Без компании'}</div>
            <button type="button" className="crm-text-button" onClick={() => openEdit(contact)} aria-label={`Редактировать ${contact.full_name}`}>Изменить</button>
          </li>
        ))}</ul>
      )}
      {formOpen && (
        <div className="crm-form-card" role="dialog" aria-modal="true" aria-labelledby="contact-form-title">
          <h3 id="contact-form-title">{editing ? 'Редактировать контакт' : 'Новый контакт'}</h3>
          <form onSubmit={submit}>
            <label>ФИО *<input required maxLength={200} value={form.full_name} onChange={(e) => updateField('full_name', e.target.value)} /></label>
            <label>Email<input type="email" maxLength={320} value={form.email ?? ''} onChange={(e) => updateField('email', e.target.value)} /></label>
            <label>Телефон<input type="tel" maxLength={40} value={form.phone ?? ''} onChange={(e) => updateField('phone', e.target.value)} /></label>
            <label>Должность<input maxLength={150} value={form.job_title ?? ''} onChange={(e) => updateField('job_title', e.target.value)} /></label>
            <label>Компания<select value={form.account_id ?? ''} onChange={(e) => updateField('account_id', e.target.value || null)}><option value="">Без компании</option>{(accounts ?? []).map((account) => <option key={account.id} value={account.id}>{account.name}</option>)}</select></label>
            <label>Заметки<textarea rows={3} maxLength={5000} value={form.notes ?? ''} onChange={(e) => updateField('notes', e.target.value)} /></label>
            {errorMessage && <p role="alert">{errorMessage}</p>}
            <div className="crm-form-actions"><button type="button" className="secondary-button" onClick={closeForm}>Отмена</button><button type="submit" disabled={saveContact.isPending || !form.full_name.trim()}>{saveContact.isPending ? 'Сохраняем…' : 'Сохранить'}</button></div>
          </form>
        </div>
      )}
    </section>
  );
}
