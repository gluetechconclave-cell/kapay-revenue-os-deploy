import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import type { SupabaseClient } from '@supabase/supabase-js';
import { useDirections } from '../directions/useDirections';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import AffiliateEnrollmentWorkspace from './AffiliateEnrollmentWorkspace';
import AffiliatePartnerContentManagement from './AffiliatePartnerContentManagement';
import AffiliatePerformanceAnalytics from './AffiliatePerformanceAnalytics';

type Commission = Pick<Database['public']['Tables']['affiliate_commissions']['Row'], 'id' | 'amount' | 'currency' | 'status' | 'expected_payout_at' | 'paid_at' | 'created_at'>;
type Payout = Pick<Database['public']['Tables']['affiliate_payouts']['Row'], 'id' | 'amount' | 'currency' | 'status' | 'requested_at' | 'paid_at' | 'created_at'>;

// Workspace predicates are a feature-branch safeguard; tenant-data flags stay off until the matching DB columns, RLS and composite FKs are validated.
function useDirectionRows<T>(table: 'affiliate_offers' | 'affiliate_campaigns' | 'affiliate_commissions' | 'affiliate_payouts', directionId: string, select: string, orderColumn: string, ascending = false) {
  const { user } = useAuth();
  const { enabled: workspaceMode, activeWorkspace } = useWorkspace();
  const workspaceId = activeWorkspace?.workspace_id ?? null;
  return useQuery({
    queryKey: [table, user?.id, directionId, workspaceId],
    enabled: Boolean(user && directionId && (!workspaceMode || workspaceId)),
    queryFn: async (): Promise<T[]> => {
      if (workspaceMode && !workspaceId) throw new Error('Не выбрана активная рабочая область.');
      let query = (getSupabaseClient() as unknown as SupabaseClient)
        .from(table)
        .select(select)
        .eq('direction_id', directionId);
      if (workspaceMode && workspaceId) query = query.eq('workspace_id', workspaceId);
      const { data, error } = await query.order(orderColumn, { ascending });
      if (error) throw error;
      return (data ?? []) as T[];
    }
  });
}

function money(amount: number | string | null, currency: string | null) {
  if (amount === null || amount === '') return '—';
  return [new Intl.NumberFormat('ru-RU', { maximumFractionDigits: 2 }).format(Number(amount)), currency].filter(Boolean).join(' ');
}

const commissionStatuses: Record<string, string> = { pending: 'Ожидает', approved: 'Подтверждена', rejected: 'Отклонена', paid: 'Выплачена', reversed: 'Отменена' };
const payoutStatuses: Record<string, string> = { pending: 'Ожидает', processing: 'Обрабатывается', paid: 'Выплачена', failed: 'Ошибка', cancelled: 'Отменена' };

function PanelHeading({ title, count, loading }: { title: string; count: number; loading: boolean }) {
  return <div className="monetization-heading"><h3>{title}</h3><span>{loading ? 'Загрузка…' : String(count) + ' записей'}</span></div>;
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
  const { enabled: workspaceMode, tenantDataReady, activeWorkspace } = useWorkspace();
  const { data: directions, isLoading, isError } = useDirections();
  const [chosenDirectionId, setChosenDirectionId] = useState('');
  const directionId = directions?.some((direction) => direction.id === chosenDirectionId) ? chosenDirectionId : directions?.[0]?.id ?? '';
  if (!workspaceMode || !tenantDataReady || !activeWorkspace) {
    return <section className="monetization-workspace" aria-labelledby="monetization-title">
      <h2 id="monetization-title">Монетизация</h2>
      <div className="monetization-panel" role="status">
        <h3>Модуль временно закрыт</h3>
        <p>Управление партнёрскими предложениями, кампаниями, комиссиями и выплатами откроется после применения и проверки workspace identity, tenant RLS и enrollment-схемы.</p>
        <p>Исторические affiliate-записи не показываются и не переназначаются автоматически: это предотвращает смешивание данных разных рабочих областей.</p>
      </div>
    </section>;
  }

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
    {!!directionId && <AffiliateEnrollmentWorkspace directionId={directionId}/>}
    {!!directionId && <AffiliatePartnerContentManagement directionId={directionId}/>}
    {!!directionId && <AffiliatePerformanceAnalytics directionId={directionId}/>}
    {!!directionId && <AffiliateCommissions directionId={directionId}/>}
    {!!directionId && <AffiliatePayouts directionId={directionId}/>}
  </section>;
}
