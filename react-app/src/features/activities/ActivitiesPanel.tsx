import { useAccounts } from '../accounts/useAccounts';
import { useActivities } from './useActivities';

const typeLabels: Record<string, string> = {
  call: 'Звонок',
  email: 'Электронная почта',
  meeting: 'Встреча',
  message: 'Сообщение',
  note: 'Заметка',
  other: 'Другое'
};

type ActivitiesPanelProps = { directionId: string };

export default function ActivitiesPanel({ directionId }: ActivitiesPanelProps) {
  const { data: activities, isLoading, isError } = useActivities(directionId);
  const { data: accounts } = useAccounts();
  const accountNames = new Map((accounts ?? []).map((account) => [account.id, account.name]));

  return (
    <section className="activities-panel" aria-labelledby="activities-title">
      <div className="operations-panel-heading">
        <h3 id="activities-title">История активности</h3>
        <span>{isLoading ? 'Загрузка…' : String(activities?.length ?? 0) + ' записей'}</span>
      </div>
      {isLoading && <p role="status">Загружаем историю активности…</p>}
      {isError && <p role="alert">Нет доступа к активности выбранного направления или данные временно недоступны.</p>}
      {!isLoading && !isError && !activities?.length && <p>Нет доступной активности для выбранного направления.</p>}
      {!!activities?.length && (
        <ol className="activities-list">
          {activities.map((activity) => (
            <li key={activity.id}>
              <div className="activity-meta">
                <span className="activity-type">{typeLabels[activity.activity_type] ?? activity.activity_type}</span>
                <time dateTime={activity.occurred_at}>{new Date(activity.occurred_at).toLocaleString('ru-RU')}</time>
              </div>
              <strong>{activity.subject}</strong>
              {activity.details && <p>{activity.details}</p>}
              {activity.account_id && <span className="activity-account">{accountNames.get(activity.account_id) ?? 'Компания недоступна'}</span>}
            </li>
          ))}
        </ol>
      )}
    </section>
  );
}
