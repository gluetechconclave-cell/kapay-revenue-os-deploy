import { useLeads } from './useLeads';

const statusLabels: Record<string, string> = {
  new: 'Новая',
  qualified: 'Квалифицирована',
  in_progress: 'В работе',
  converted: 'Конвертирована',
  lost: 'Потеряна'
};

type LeadsPanelProps = { directionId: string };

export default function LeadsPanel({ directionId }: LeadsPanelProps) {
  const { data: leads, isLoading, isError } = useLeads(directionId);

  return (
    <section className="leads-panel" aria-labelledby="leads-title">
      <div className="leads-heading">
        <h3 id="leads-title">Лиды</h3>
        <span>{isLoading ? 'Загрузка…' : String(leads?.length ?? 0) + ' записей'}</span>
      </div>
      {isLoading && <p role="status">Загружаем лиды…</p>}
      {isError && <p role="alert">Нет доступа к лидам выбранного направления или данные временно недоступны.</p>}
      {!isLoading && !isError && !leads?.length && <p>Нет доступных лидов для выбранного направления.</p>}
      {!!leads?.length && (
        <div className="leads-table-wrap">
          <table className="leads-table">
            <thead><tr><th scope="col">Лид</th><th scope="col">Источник</th><th scope="col">Статус</th><th scope="col">Оценка</th></tr></thead>
            <tbody>
              {leads.map((lead) => (
                <tr key={lead.id}>
                  <td className="lead-title">{lead.title}</td>
                  <td>{lead.source || '—'}</td>
                  <td><span className="lead-status">{statusLabels[lead.status] ?? lead.status}</span></td>
                  <td className="lead-score">{lead.score ?? '—'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
