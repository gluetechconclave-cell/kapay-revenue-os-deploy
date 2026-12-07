import { useState } from 'react';
import { useDirections } from '../directions/useDirections';
import { useLeads } from './useLeads';

const statusLabels: Record<string, string> = {
  new: 'Новая',
  qualified: 'Квалифицирована',
  in_progress: 'В работе',
  converted: 'Конвертирована',
  lost: 'Потеряна'
};

export default function LeadsPanel() {
  const { data: directions, isLoading: directionsLoading, isError: directionsError } = useDirections();
  const [chosenDirectionId, setChosenDirectionId] = useState('');
  const directionId = directions?.some((direction) => direction.id === chosenDirectionId)
    ? chosenDirectionId
    : directions?.[0]?.id ?? '';
  const { data: leads, isLoading, isError } = useLeads(directionId);

  return (
    <section className="leads-panel" aria-labelledby="leads-title">
      <div className="leads-heading">
        <h2 id="leads-title">Лиды и сделки</h2>
        {!directionsLoading && !directionsError && !!directions?.length && (
          <label className="lead-filter" htmlFor="lead-direction">
            Направление
            <select
              id="lead-direction"
              value={directionId}
              onChange={(event) => setChosenDirectionId(event.target.value)}
            >
              {directions.map((direction) => (
                <option key={direction.id} value={direction.id}>
                  {direction.code} · {direction.name}
                </option>
              ))}
            </select>
          </label>
        )}
      </div>
      {directionsLoading && <p role="status">Загружаем направления…</p>}
      {directionsError && <p role="alert">Не удалось загрузить направления для фильтра.</p>}
      {!directionsLoading && !directionsError && !directions?.length && <p>Нет доступных направлений.</p>}
      {!!directionId && isLoading && <p role="status">Загружаем лиды…</p>}
      {!!directionId && isError && <p role="alert">Нет доступа к лидам выбранного направления или данные временно недоступны.</p>}
      {!!directionId && !isLoading && !isError && !leads?.length && <p>Нет доступных лидов для выбранного направления.</p>}
      {!!leads?.length && (
        <div className="leads-table-wrap">
          <table className="leads-table">
            <thead>
              <tr>
                <th scope="col">Лид</th>
                <th scope="col">Источник</th>
                <th scope="col">Статус</th>
                <th scope="col">Оценка</th>
              </tr>
            </thead>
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
