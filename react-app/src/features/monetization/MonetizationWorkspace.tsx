import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';
import { useDirections } from '../directions/useDirections';
import AffiliateManagementPanel from './AffiliateManagementPanel';

type Offer = Pick<Database['public']['Tables']['affiliate_offers']['Row'], 'id' | 'name' | 'category' | 'commission_type' | 'commission_value' | 'commission_currency' | 'score_total' | 'status'>;
type Campaign = Pick<Database['public']['Tables']['affiliate_campaigns']['Row'], 'id' | 'name' | 'channel' | 'status' | 'budget' | 'budget_currency' | 'start_date' | 'end_date'>;
type Commission = Pick<Database['public']['Tables']['affiliate_commissions']['Row'], 'id' | 'amount' | 'currency' | 'status' | 'expected_payout_at' | 'paid_at' | 'created_at'>;
type Payout = Pick<Database['public']['Tables']['affiliate_payouts']['Row'], 'id' | 'amount' | 'currency' | 'status' | 'requested_at' | 'paid_at' | 'created_at'>;

function useDirectionRows<T>(table: 'affiliate_offers' | 'affiliate_campaigns' | 'affiliate_commissions' | 'affiliate_payouts', directionId: string, select: string, orderColumn: string, ascending = false) {
  const { user } = useAuth();
  return useQuery({
    queryKey: [table, user?.id, directionId],
    enabled: Boolean(user && directionId),
    queryFn: async (): Promise<T[]> => {
      const { data, error } = await getSupabaseClient()
        .from(table)
        .select(select)
        .eq('direction_id', directionId)
        .order(orderColumn, { ascending });
      if (error) throw error;
      return (data ?? []) as T[];
    }
  });
}

function money(amount: number | string | null, currency: string | null) {
  if (amount === null || amount === '') return '—';
  return [new Intl.NumberFormat('ru-RU', { maximumFractionDigits: 2 }).format(Number(amount)), currency].filter(Boolean).join(' ');
}

const offerStatuses: Record<string, string> = { research: 'Исследование', approved: 'Одобрено', active: 'Активно', paused: 'Приостановлено', rejected: 'Отклонено', archived: 'В архиве' };
const campaignStatuses: Record<string, string> = { draft: 'Черновик', planned: 'Запланирована', active: 'Активна', paused: 'Приостановлена', completed: 'Завершена', cancelled: 'Отменена' };
const commissionStatuses: Record<string, string> = { pending: 'Ожидает', approved: 'Подтверждена', rejected: 'Отклонена', paid: 'Выплачена', reversed: 'Отменена' };
const payoutStatuses: Record<string, string> = { pending: 'Ожидает', processing: 'Обрабатывается', paid: 'Выплачена', failed: 'Ошибка', cancelled: 'Отменена' };
const commissionTypes: Record<string, string> = { cpa: 'CPA', cpl: 'CPL', revshare: 'RevShare', recurring: 'Регулярная', hybrid: 'Гибридная', flat: 'Фиксированная', unknown: 'Неизвестно' };

function PanelHeading({ title, count, loading }: { title: string; count: number; loading: boolean }) {
  return <div className="monetization-heading"><h3>{title}</h3><span>{loading ? 'Загрузка…' : String(count) + ' записей'}</span></div>;
}

function AffiliateOffers({ directionId }: { directionId: string }) {
  const { data, isLoading, isError } = useDirectionRows<Offer>('affiliate_offers', directionId, 'id,name,category,commission_type,commission_value,commission_currency,score_total,status', 'name', true);
  return <section className="monetization-panel" aria-labelledby="offers-title">
    <div id="offers-title"><PanelHeading title="Партнёрские офферы" count={data?.length ?? 0} loading={isLoading}/></div>
    {isLoading && <p role="status">Загружаем офферы…</p>}
    {isError && <p role="alert">Нет доступа к офферам выбранного направления или данные временно недоступны.</p>}
    {!isLoading && !isError && !data?.length && <p>Нет доступных офферов для выбранного направления.</p>}
    {!!data?.length && <div className="monetization-table-wrap"><table className="monetization-table"><thead><tr><th>Оффер</th><th>Категория</th><th>Модель</th><th>Комиссия</th><th>Оценка</th><th>Статус</th></tr></thead><tbody>
      {data.map((item) => <tr key={item.id}><td className="monetization-title">{item.name}</td><td>{item.category || '—'}</td><td>{commissionTypes[item.commission_type] ?? item.commission_type}</td><td>{item.commission_value === null ? '—' : money(item.commission_value, item.commission_currency)}</td><td>{item.score_total ?? '—'}</td><td><span className="monetization-status">{offerStatuses[item.status] ?? item.status}</span></td></tr>)}
    </tbody></table></div>}
  </section>;
}

function AffiliateCampaigns({ directionId }: { directionId: string }) {
  const { data, isLoading, isError } = useDirectionRows<Campaign>('affiliate_campaigns', directionId, 'id,name,channel,status,budget,budget_currency,start_date,end_date', 'created_at');
  return <section className="monetization-panel" aria-labelledby="campaigns-title">
    <div id="campaigns-title"><PanelHeading title="Рекламные кампании" count={data?.length ?? 0} loading={isLoading}/></div>
    {isLoading && <p role="status">Загружаем кампании…</p>}
    {isError && <p role="alert">Нет доступа к кампаниям выбранного направления или данные временно недоступны.</p>}
    {!isLoading && !isError && !data?.length && <p>Нет доступных кампаний для выбранного направления.</p>}
    {!!data?.length && <div className="monetization-table-wrap"><table className="monetization-table"><thead><tr><th>Кампания</th><th>Канал</th><th>Бюджет</th><th>Период</th><th>Статус</th></tr></thead><tbody>
      {data.map((item) => <tr key={item.id}><td className="monetization-title">{item.name}</td><td>{item.channel}</td><td>{money(item.budget, item.budget_currency)}</td><td>{item.start_date ?? '—'} — {item.end_date ?? '—'}</td><td><span className="monetization-status">{campaignStatuses[item.status] ?? item.status}</span></td></tr>)}
    </tbody></table></div>}
  </section>;
}

function AffiliateCommissions({ directionId }: { directionId: string }) {
  const { data, isLoading, isError } = useDirectionRows<Commission>('affiliate_commissions', directionId, 'id,amount,currency,status,expected_payout_at,paid_at,created_at', 'created_at');
  return <section className="monetization-panel" aria-labelledby="commissions-title">
    <div id="commissions-title"><PanelHeading title="Комиссии" count={data?.length ?? 0} loading={isLoading}/></div>
    {isLoading && <p role="status">Загружаем комиссии…</p>}
    {isError && <p role="alert">Нет доступа к комиссиям выбранного направления или данные временно недоступны.</p>}
    {!isLoading && !isError && !data?.length && <p>Нет доступных комиссий для выбранного направления.</p>}
    {!!data?.length && <div className="monetization-table-wrap"><table className="monetization-table"><thead><tr><th>Сумма</th><th>Статус</th><th>Ожидаемая выплата</th><th>Дата выплаты</th></tr></thead><tbody>
      {data.map((item) => <tr key={item.id}><td className="monetization-title">{money(item.amount, item.currency)}</td><td><span className="monetization-status">{commissionStatuses[item.status] ?? item.status}</span></td><td>{item.expected_payout_at ?? '—'}</td><td>{item.paid_at ? new Date(item.paid_at).toLocaleDateString('ru-RU') : '—'}</td></tr>)}
    </tbody></table></div>}
  </section>;
}

function AffiliatePayouts({ directionId }: { directionId: string }) {
  const { data, isLoading, isError } = useDirectionRows<Payout>('affiliate_payouts', directionId, 'id,amount,currency,status,requested_at,paid_at,created_at', 'created_at');
  return <section className="monetization-panel" aria-labelledby="payouts-title">
    <div id="payouts-title"><PanelHeading title="Выплаты" count={data?.length ?? 0} loading={isLoading}/></div>
    {isLoading && <p role="status">Загружаем выплаты…</p>}
    {isError && <p role="alert">Нет доступа к выплатам выбранного направления или данные временно недоступны.</p>}
    {!isLoading && !isError && !data?.length && <p>Нет доступных выплат для выбранного направления.</p>}
    {!!data?.length && <div className="monetization-table-wrap"><table className="monetization-table"><thead><tr><th>Сумма</th><th>Статус</th><th>Запрошена</th><th>Выплачена</th></tr></thead><tbody>
      {data.map((item) => <tr key={item.id}><td className="monetization-title">{money(item.amount, item.currency)}</td><td><span className="monetization-status">{payoutStatuses[item.status] ?? item.status}</span></td><td>{item.requested_at ? new Date(item.requested_at).toLocaleDateString('ru-RU') : '—'}</td><td>{item.paid_at ? new Date(item.paid_at).toLocaleDateString('ru-RU') : '—'}</td></tr>)}
    </tbody></table></div>}
  </section>;
}

export default function MonetizationWorkspace() {
  const { data: directions, isLoading, isError } = useDirections();
  const [chosenDirectionId, setChosenDirectionId] = useState('');
  const directionId = directions?.some((direction) => direction.id === chosenDirectionId) ? chosenDirectionId : directions?.[0]?.id ?? '';
  return <section className="monetization-workspace" aria-labelledby="monetization-title">
    <div className="monetization-workspace-heading"><h2 id="monetization-title">Монетизация</h2>
      {!isLoading && !isError && !!directions?.length && <label className="lead-filter" htmlFor="monetization-direction">Направление
        <select id="monetization-direction" value={directionId} onChange={(event) => setChosenDirectionId(event.target.value)}>
          {directions.map((direction) => <option key={direction.id} value={direction.id}>{direction.code} · {direction.name}</option>)}
        </select>
      </label>}
    </div>
    {isLoading && <p role="status">Загружаем направления…</p>}
    {isError && <p role="alert">Не удалось загрузить направления для фильтра.</p>}
    {!isLoading && !isError && !directions?.length && <p>Нет доступных направлений.</p>}
    {!!directionId && <AffiliateManagementPanel directionId={directionId}/>}
    {!!directionId && <AffiliateCampaigns directionId={directionId}/>}
    {!!directionId && <AffiliateCommissions directionId={directionId}/>}
    {!!directionId && <AffiliatePayouts directionId={directionId}/>}
  </section>;
}
