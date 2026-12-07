import { useState } from 'react';
import { useDirections } from '../directions/useDirections';
import LeadsPanel from '../leads/LeadsPanel';
import OpportunitiesPanel from '../opportunities/OpportunitiesPanel';

export default function SalesWorkspace() {
  const { data: directions, isLoading, isError } = useDirections();
  const [chosenDirectionId, setChosenDirectionId] = useState('');
  const directionId = directions?.some((direction) => direction.id === chosenDirectionId)
    ? chosenDirectionId
    : directions?.[0]?.id ?? '';

  return (
    <section className="sales-workspace" aria-labelledby="sales-workspace-title">
      <div className="sales-workspace-heading">
        <h2 id="sales-workspace-title">Продажи</h2>
        {!isLoading && !isError && !!directions?.length && (
          <label className="lead-filter" htmlFor="sales-direction">
            Направление
            <select id="sales-direction" value={directionId} onChange={(event) => setChosenDirectionId(event.target.value)}>
              {directions.map((direction) => <option key={direction.id} value={direction.id}>{direction.code} · {direction.name}</option>)}
            </select>
          </label>
        )}
      </div>
      {isLoading && <p role="status">Загружаем направления…</p>}
      {isError && <p role="alert">Не удалось загрузить направления для фильтра.</p>}
      {!isLoading && !isError && !directions?.length && <p>Нет доступных направлений.</p>}
      {!!directionId && <LeadsPanel directionId={directionId} />}
      {!!directionId && <OpportunitiesPanel directionId={directionId} />}
    </section>
  );
}
