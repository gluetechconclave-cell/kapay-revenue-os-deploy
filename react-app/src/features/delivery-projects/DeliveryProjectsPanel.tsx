import { useAccounts } from '../accounts/useAccounts';
import { useDeliveryProjects } from './useDeliveryProjects';

const statusLabels: Record<string, string> = {
  planned: 'Запланирован',
  active: 'В работе',
  on_hold: 'На паузе',
  completed: 'Завершён',
  cancelled: 'Отменён'
};

type DeliveryProjectsPanelProps = { directionId: string };

export default function DeliveryProjectsPanel({ directionId }: DeliveryProjectsPanelProps) {
  const { data: projects, isLoading, isError } = useDeliveryProjects(directionId);
  const { data: accounts } = useAccounts();
  const accountNames = new Map((accounts ?? []).map((account) => [account.id, account.name]));

  return (
    <section className="delivery-projects-panel" aria-labelledby="delivery-projects-title">
      <div className="operations-panel-heading">
        <h3 id="delivery-projects-title">Проекты исполнения</h3>
        <span>{isLoading ? 'Загрузка…' : String(projects?.length ?? 0) + ' записей'}</span>
      </div>
      {isLoading && <p role="status">Загружаем проекты…</p>}
      {isError && <p role="alert">Нет доступа к проектам выбранного направления или данные временно недоступны.</p>}
      {!isLoading && !isError && !projects?.length && <p>Нет доступных проектов для выбранного направления.</p>}
      {!!projects?.length && (
        <div className="operations-table-wrap">
          <table className="operations-table">
            <thead><tr><th scope="col">Проект</th><th scope="col">Компания</th><th scope="col">Статус</th><th scope="col">Начало</th><th scope="col">Завершение</th></tr></thead>
            <tbody>
              {projects.map((project) => (
                <tr key={project.id}>
                  <td className="operations-title">{project.name}</td>
                  <td>{accountNames.get(project.account_id) ?? '—'}</td>
                  <td><span className="operations-status">{statusLabels[project.status] ?? project.status}</span></td>
                  <td>{project.start_date ?? '—'}</td>
                  <td>{project.end_date ?? '—'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
