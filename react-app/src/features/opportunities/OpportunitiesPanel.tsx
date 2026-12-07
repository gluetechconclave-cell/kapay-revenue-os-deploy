import { useAccounts } from '../accounts/useAccounts';
import { useOpportunities } from './useOpportunities';

const stageLabels: Record<string, string> = {
  new: 'Новая',
  discovery: 'Выявление потребности',
  proposal: 'Предложение',
  negotiation: 'Переговоры',
  won: 'Выиграна',
  lost: 'Проиграна'
};

type OpportunitiesPanelProps = { directionId: string };

export default function OpportunitiesPanel({ directionId }: OpportunitiesPanelProps) {
  const { data: opportunities, isLoading, isError } = useOpportunities(directionId);
  const { data: accounts } = useAccounts();
  const accountNames = new Map((accounts ?? []).map((account) => [account.id, account.name]));

  return (
    <section className="opportunities-panel" aria-labelledby="opportunities-title">
      <div className="opportunities-heading">
        <h3 id="opportunities-title">Сделки</h3>
        <span>{isLoading ? 'Загрузка…' : String(opportunities?.length ?? 0) + ' записей'}</span>
      </div>
      {isLoading && <p role="status">Загружаем сделки…</p>}
      {isError && <p role="alert">Нет доступа к сделкам выбранного направления или данные временно недоступны.</p>}
      {!isLoading && !isError && !opportunities?.length && <p>Нет доступных сделок для выбранного направления.</p>}
      {!!opportunities?.length && (
        <div className="opportunities-table-wrap">
          <table className="opportunities-table">
            <thead><tr><th scope="col">Сделка</th><th scope="col">Компания</th><th scope="col">Сумма</th><th scope="col">Этап</th><th scope="col">Вероятность</th><th scope="col">Закрытие</th></tr></thead>
            <tbody>
              {opportunities.map((opportunity) => (
                <tr key={opportunity.id}>
                  <td className="opportunity-title">{opportunity.title}</td>
                  <td>{accountNames.get(opportunity.account_id) ?? '—'}</td>
                  <td className="opportunity-amount">{new Intl.NumberFormat('ru-RU', { maximumFractionDigits: 2 }).format(Number(opportunity.amount))} {opportunity.currency}</td>
                  <td><span className="opportunity-stage">{stageLabels[opportunity.stage] ?? opportunity.stage}</span></td>
                  <td>{opportunity.probability}%</td>
                  <td>{opportunity.expected_close_date ?? '—'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
