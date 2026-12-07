import { useState } from 'react';
import { useDirections } from '../directions/useDirections';
import TasksPanel from '../tasks/TasksPanel';
import DeliveryProjectsPanel from '../delivery-projects/DeliveryProjectsPanel';
import ActivitiesPanel from '../activities/ActivitiesPanel';

export default function OperationsWorkspace() {
  const { data: directions, isLoading, isError } = useDirections();
  const [chosenDirectionId, setChosenDirectionId] = useState('');
  const directionId = directions?.some((direction) => direction.id === chosenDirectionId)
    ? chosenDirectionId
    : directions?.[0]?.id ?? '';

  return (
    <section className="operations-workspace" aria-labelledby="operations-title">
      <div className="operations-workspace-heading">
        <h2 id="operations-title">Операции</h2>
        {!isLoading && !isError && !!directions?.length && (
          <label className="lead-filter" htmlFor="operations-direction">
            Направление
            <select id="operations-direction" value={directionId} onChange={(event) => setChosenDirectionId(event.target.value)}>
              {directions.map((direction) => <option key={direction.id} value={direction.id}>{direction.code} · {direction.name}</option>)}
            </select>
          </label>
        )}
      </div>
      {isLoading && <p role="status">Загружаем направления…</p>}
      {isError && <p role="alert">Не удалось загрузить направления для фильтра.</p>}
      {!isLoading && !isError && !directions?.length && <p>Нет доступных направлений.</p>}
      {!!directionId && <TasksPanel directionId={directionId} />}
      {!!directionId && <DeliveryProjectsPanel directionId={directionId} />}
      {!!directionId && <ActivitiesPanel directionId={directionId} />}
    </section>
  );
}
