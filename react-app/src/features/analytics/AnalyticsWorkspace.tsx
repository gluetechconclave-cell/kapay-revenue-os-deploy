import { useMemo, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';
import { useDirections } from '../directions/useDirections';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import type { SupabaseClient } from '@supabase/supabase-js';
import { assertAffiliateWorkspaceScope } from '../monetization/affiliateWorkspaceDataContract';

type LeadMetric = Pick<Database['public']['Tables']['leads']['Row'], 'id' | 'status'>;
type OpportunityMetric = Pick<Database['public']['Tables']['opportunities']['Row'], 'id' | 'amount' | 'currency' | 'probability'>;
type ConversionMetric = Pick<Database['public']['Tables']['affiliate_conversions']['Row'], 'id' | 'status' | 'amount' | 'currency'>;
type CommissionMetric = Pick<Database['public']['Tables']['affiliate_commissions']['Row'], 'id' | 'status' | 'amount' | 'currency'>;
type AnalyticsData = { leads: LeadMetric[]; opportunities: OpportunityMetric[]; conversions: ConversionMetric[]; commissions: CommissionMetric[] };

function useDirectionAnalytics(directionId: string) {
  const { user } = useAuth();
  const { enabled: workspaceMode, activeWorkspace } = useWorkspace();
  const workspaceId = activeWorkspace?.workspace_id ?? null;
  return useQuery({
    queryKey: ['direction-analytics', user?.id, directionId, workspaceId],
    enabled: Boolean(user && directionId && (!workspaceMode || workspaceId)),
    queryFn: async (): Promise<AnalyticsData> => {
      if (workspaceMode && !workspaceId) throw new Error('Не выбрана активная рабочая область.');
      // Leads/opportunities are tenant-scoped, but affiliate finance rows are not.
      // Block the combined report before issuing any reads until finance ownership is migrated.
      assertAffiliateWorkspaceScope('affiliate_commissions', workspaceMode, workspaceId);
      const supabase = getSupabaseClient() as unknown as SupabaseClient;
      const leadsQuery = supabase.from('leads').select('id,status').eq('direction_id', directionId);
      const opportunitiesQuery = supabase.from('opportunities').select('id,amount,currency,probability').eq('direction_id', directionId);
      const conversionsQuery = supabase.from('affiliate_conversions').select('id,status,amount,currency').eq('direction_id', directionId);
      const commissionsQuery = supabase.from('affiliate_commissions').select('id,status,amount,currency').eq('direction_id', directionId);
      const [leads, opportunities, conversions, commissions] = await Promise.all([
        workspaceMode && workspaceId ? leadsQuery.eq('workspace_id', workspaceId) : leadsQuery,
        workspaceMode && workspaceId ? opportunitiesQuery.eq('workspace_id', workspaceId) : opportunitiesQuery,
        workspaceMode && workspaceId ? conversionsQuery.eq('workspace_id', workspaceId) : conversionsQuery,
        workspaceMode && workspaceId ? commissionsQuery.eq('workspace_id', workspaceId) : commissionsQuery
      ]);
      if (leads.error) throw leads.error;
      if (opportunities.error) throw opportunities.error;
      if (conversions.error) throw conversions.error;
      if (commissions.error) throw commissions.error;
      return {
        leads: leads.data ?? [],
        opportunities: opportunities.data ?? [],
        conversions: conversions.data ?? [],
        commissions: commissions.data ?? []
      };
    }
  });
}

function groupAmounts<T extends { amount: number; currency: string | null }>(rows: T[], multiplier: (row: T) => number = () => 1) {
  const totals = new Map<string, number>();
  for (const row of rows) {
    const currency = row.currency ?? '—';
    totals.set(currency, (totals.get(currency) ?? 0) + Number(row.amount) * multiplier(row));
  }
  return [...totals.entries()].sort(([a], [b]) => a.localeCompare(b));
}

function amountLabel(amount: number, currency: string) {
  return [new Intl.NumberFormat('ru-RU', { maximumFractionDigits: 2 }).format(amount), currency].join(' ');
}

export default function AnalyticsWorkspace() {
  const { data: directions, isLoading: directionsLoading, isError: directionsError } = useDirections();
  const [chosenDirectionId, setChosenDirectionId] = useState('');
  const directionId = directions?.some((direction) => direction.id === chosenDirectionId) ? chosenDirectionId : directions?.[0]?.id ?? '';
  const { data, isLoading, isError } = useDirectionAnalytics(directionId);

  const summary = useMemo(() => {
    if (!data) return null;
    return {
      leads: data.leads.length,
      qualifiedLeads: data.leads.filter((item) => ['qualified', 'in_progress'].includes(item.status)).length,
      opportunities: data.opportunities.length,
      weightedPipeline: groupAmounts(data.opportunities, (item) => item.probability / 100),
      conversions: data.conversions.length,
      approvedConversions: data.conversions.filter((item) => item.status === 'approved').length,
      approvedCommissions: groupAmounts(data.commissions.filter((item) => ['approved', 'paid'].includes(item.status)))
    };
  }, [data]);

  return (
    <section className="analytics-workspace" aria-labelledby="analytics-title">
      <div className="analytics-workspace-heading">
        <h2 id="analytics-title">Аналитика</h2>
        {!directionsLoading && !directionsError && !!directions?.length && (
          <label className="lead-filter" htmlFor="analytics-direction">
            Направление
            <select id="analytics-direction" value={directionId} onChange={(event) => setChosenDirectionId(event.target.value)}>
              {directions.map((direction) => <option key={direction.id} value={direction.id}>{direction.code} · {direction.name}</option>)}
            </select>
          </label>
        )}
      </div>
      {directionsLoading && <p role="status">Загружаем направления…</p>}
      {directionsError && <p role="alert">Не удалось загрузить направления для аналитики.</p>}
      {!directionsLoading && !directionsError && !directions?.length && <p>Нет доступных направлений.</p>}
      {!!directionId && isLoading && <p role="status">Собираем показатели из Supabase…</p>}
      {!!directionId && isError && <p role="alert">Не удалось загрузить аналитику выбранного направления.</p>}
      {summary && (
        <>
          <div className="analytics-kpi-grid">
            <article className="analytics-kpi"><span>Лиды</span><strong>{summary.leads}</strong><small>{summary.qualifiedLeads} квалифицировано / в работе</small></article>
            <article className="analytics-kpi"><span>Сделки</span><strong>{summary.opportunities}</strong><small>В текущей воронке</small></article>
            <article className="analytics-kpi"><span>Конверсии</span><strong>{summary.conversions}</strong><small>{summary.approvedConversions} подтверждено</small></article>
          </div>
          <section className="analytics-panel" aria-labelledby="pipeline-title">
            <h3 id="pipeline-title">Взвешенная воронка</h3>
            <p className="analytics-note">Расчёт: сумма сделки × вероятность закрытия. Это прогноз, а не полученная выручка.</p>
            {!summary.weightedPipeline.length && <p>Нет данных по сделкам.</p>}
            {!!summary.weightedPipeline.length && <ul className="analytics-amount-list">{summary.weightedPipeline.map(([currency, amount]) => <li key={currency}><span>{currency}</span><strong>{amountLabel(amount, currency)}</strong></li>)}</ul>}
          </section>
          <section className="analytics-panel" aria-labelledby="commissions-title">
            <h3 id="commissions-title">Подтверждённые комиссии</h3>
            <p className="analytics-note">Сумма статусов «Подтверждена» и «Выплачена», без смешивания валют.</p>
            {!summary.approvedCommissions.length && <p>Нет подтверждённых комиссий.</p>}
            {!!summary.approvedCommissions.length && <ul className="analytics-amount-list">{summary.approvedCommissions.map(([currency, amount]) => <li key={currency}><span>{currency}</span><strong>{amountLabel(amount, currency)}</strong></li>)}</ul>}
          </section>
        </>
      )}
    </section>
  );
}
