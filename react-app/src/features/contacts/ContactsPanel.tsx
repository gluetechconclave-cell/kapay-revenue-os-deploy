import { useAccounts } from '../accounts/useAccounts';
import { useContacts } from './useContacts';

export default function ContactsPanel() {
  const { data: contacts, isLoading, isError } = useContacts();
  const { data: accounts, isLoading: accountsLoading } = useAccounts();
  const accountNames = new Map((accounts ?? []).map((account) => [account.id, account.name]));

  return (
    <section className="contacts-panel" aria-labelledby="contacts-title">
      <div className="contacts-heading">
        <h2 id="contacts-title">Контакты CRM</h2>
        <span>{isLoading ? 'Загрузка…' : String(contacts?.length ?? 0) + ' записей'}</span>
      </div>
      {isLoading && <p role="status">Загружаем контакты из Supabase…</p>}
      {isError && <p role="alert">Не удалось загрузить контакты. Проверьте доступ и повторите попытку.</p>}
      {!isLoading && !isError && !contacts?.length && <p>Контактов пока нет.</p>}
      {!!contacts?.length && (
        <ul className="contacts-list">
          {contacts.map((contact) => (
            <li key={contact.id}>
              <div>
                <div className="contact-name">{contact.full_name}</div>
                {contact.job_title && <div className="contact-role">{contact.job_title}</div>}
              </div>
              <div className="contact-details">
                {contact.email && <span>{contact.email}</span>}
                {contact.phone && <span>{contact.phone}</span>}
              </div>
              <div className="contact-company">
                {contact.account_id
                  ? accountNames.get(contact.account_id) ?? (accountsLoading ? 'Загрузка компании…' : 'Компания недоступна')
                  : 'Без компании'}
              </div>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
