import { useAccounts } from './useAccounts';

const statusLabels: Record<string, string> = {
  prospect: 'Потенциальный',
  active: 'Активный',
  inactive: 'Неактивный',
  former: 'Бывший'
};

export default function AccountsPanel() {
  const { data, isLoading, isError } = useAccounts();

  return (
    <section className="accounts-panel" aria-labelledby="accounts-title">
      <div className="accounts-heading">
        <h2 id="accounts-title">Компании CRM</h2>
        <span>{isLoading ? 'Загрузка…' : String(data?.length ?? 0) + ' записей'}</span>
      </div>
      {isLoading && <p role="status">Загружаем компании из Supabase…</p>}
      {isError && <p role="alert">Не удалось загрузить компании. Проверьте доступ и повторите попытку.</p>}
      {!isLoading && !isError && !data?.length && <p>Компаний пока нет.</p>}
      {!!data?.length && (
        <div className="accounts-table-wrap">
          <table className="accounts-table">
            <thead>
              <tr>
                <th scope="col">Компания</th>
                <th scope="col">Отрасль</th>
                <th scope="col">Размер</th>
                <th scope="col">Статус</th>
              </tr>
            </thead>
            <tbody>
              {data.map((account) => (
                <tr key={account.id}>
                  <td>
                    <div className="account-name">{account.name}</div>
                    {(account.city || account.country) && (
                      <div className="account-location">
                        {[account.city, account.country].filter(Boolean).join(', ')}
                      </div>
                    )}
                  </td>
                  <td>{account.industry || '—'}</td>
                  <td>{account.company_size || '—'}</td>
                  <td><span className="account-status">{statusLabels[account.status] ?? account.status}</span></td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
