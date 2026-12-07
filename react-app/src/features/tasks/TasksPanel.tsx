import { useAccounts } from '../accounts/useAccounts';
import { useTasks } from './useTasks';

const statusLabels: Record<string, string> = {
  todo: 'К выполнению',
  in_progress: 'В работе',
  done: 'Выполнена',
  cancelled: 'Отменена'
};
const priorityLabels: Record<string, string> = {
  low: 'Низкий',
  normal: 'Обычный',
  high: 'Высокий',
  urgent: 'Срочно'
};

type TasksPanelProps = { directionId: string };

export default function TasksPanel({ directionId }: TasksPanelProps) {
  const { data: tasks, isLoading, isError } = useTasks(directionId);
  const { data: accounts } = useAccounts();
  const accountNames = new Map((accounts ?? []).map((account) => [account.id, account.name]));

  return (
    <section className="tasks-panel" aria-labelledby="tasks-title">
      <div className="operations-panel-heading">
        <h3 id="tasks-title">Задачи</h3>
        <span>{isLoading ? 'Загрузка…' : String(tasks?.length ?? 0) + ' записей'}</span>
      </div>
      {isLoading && <p role="status">Загружаем задачи…</p>}
      {isError && <p role="alert">Нет доступа к задачам выбранного направления или данные временно недоступны.</p>}
      {!isLoading && !isError && !tasks?.length && <p>Нет доступных задач для выбранного направления.</p>}
      {!!tasks?.length && (
        <div className="operations-table-wrap">
          <table className="operations-table">
            <thead><tr><th scope="col">Задача</th><th scope="col">Компания</th><th scope="col">Приоритет</th><th scope="col">Статус</th><th scope="col">Срок</th></tr></thead>
            <tbody>
              {tasks.map((task) => (
                <tr key={task.id}>
                  <td className="operations-title">{task.title}</td>
                  <td>{task.account_id ? accountNames.get(task.account_id) ?? '—' : '—'}</td>
                  <td>{priorityLabels[task.priority] ?? task.priority}</td>
                  <td><span className="operations-status">{statusLabels[task.status] ?? task.status}</span></td>
                  <td>{task.due_at ? new Date(task.due_at).toLocaleDateString('ru-RU') : '—'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
