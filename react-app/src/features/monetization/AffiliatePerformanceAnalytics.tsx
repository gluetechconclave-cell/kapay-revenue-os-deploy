import { useMemo } from 'react';
import { useQuery } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import { useAuth } from '../auth/AuthProvider';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import type { SupabaseClient } from '@supabase/supabase-js';
import { calculateAffiliateFinanceSummary } from './affiliateFinanceSummary';
import { reconcileAffiliatePayouts } from './affiliatePayoutReconciliation';
import { classifyAffiliateFinanceAging } from './affiliateFinanceAging';
import { assertAffiliateWorkspaceScope } from './affiliateWorkspaceDataContract';

type ClickRow = { id: string; click_ref: string; clicked_at: string; source: string | null; medium: string | null; campaign: string | null; is_test: boolean };
type ConversionRow = { id: string; click_id: string | null; conversion_type: string; occurred_at: string; amount: number | null; currency: string | null; status: string; source: string | null };
type CommissionRow = { id: string; conversion_id: string | null; payout_id: string | null; amount: number; currency: string; status: 'pending' | 'approved' | 'rejected' | 'paid' | 'reversed'; expected_payout_at: string | null; created_at: string };
type PayoutRow = { id: string; amount: number; currency: string; status: string; paid_at: string | null; requested_at: string | null; created_at: string };
type LinkRow = { id: string; label: string; tracking_id: string; status: string; campaign_id: string | null; offer_id: string | null };
type ExpenseRow = { id: string; amount: number; currency: string; status: 'planned' | 'incurred' | 'refunded'; occurred_on: string; expense_type: string; campaign_id: string | null };

async function fetchAllPages<T>(fetchPage: (from: number, to: number) => PromiseLike<{ data: T[] | null; error: { message: string } | null }>): Promise<T[]> {
  const pageSize = 1000;
  const rows: T[] = [];
  for (let from = 0; ; from += pageSize) {
    const { data, error } = await fetchPage(from, from + pageSize - 1);
    if (error) throw new Error(error.message);
    const page = data ?? [];
    rows.push(...page);
    if (page.length < pageSize) return rows;
  }
}

function useAffiliatePerformance(directionId: string) {
  const { user } = useAuth();
  const { enabled: workspaceMode, activeWorkspace } = useWorkspace();
  const workspaceId = activeWorkspace?.workspace_id ?? null;
  return useQuery({
    queryKey: ['affiliate-performance', user?.id, directionId, workspaceId],
    enabled: Boolean(user && directionId && (!workspaceMode || workspaceId)),
    staleTime: 60_000,
    refetchOnWindowFocus: true,
    queryFn: async () => {
      if (workspaceMode && !workspaceId) throw new Error('Не выбрана активная рабочая область.');
      // Finance tables have no approved workspace ownership/RLS contract yet.
      // Block the entire combined report before issuing any partial cross-tenant reads.
      assertAffiliateWorkspaceScope('affiliate_commissions', workspaceMode, workspaceId);
      const client = getSupabaseClient() as unknown as SupabaseClient;
      const [clicks, conversions, commissions, links, expenses, payouts] = await Promise.all([
        fetchAllPages<ClickRow>((from, to) => {
          let query = client.from('affiliate_clicks').select('id,click_ref,clicked_at,source,medium,campaign,is_test').eq('direction_id', directionId);
          if (workspaceMode && workspaceId) query = query.eq('workspace_id', workspaceId);
          return query.order('clicked_at', { ascending: false }).range(from, to);
        }),
        fetchAllPages<ConversionRow>((from, to) => {
          let query = client.from('affiliate_conversions').select('id,click_id,conversion_type,occurred_at,amount,currency,status,source').eq('direction_id', directionId);
          if (workspaceMode && workspaceId) query = query.eq('workspace_id', workspaceId);
          return query.order('occurred_at', { ascending: false }).range(from, to);
        }),
        fetchAllPages<CommissionRow>((from, to) => {
          let query = client.from('affiliate_commissions').select('id,conversion_id,payout_id,amount,currency,status,expected_payout_at,created_at').eq('direction_id', directionId);
          if (workspaceMode && workspaceId) query = query.eq('workspace_id', workspaceId);
          return query.order('created_at', { ascending: false }).range(from, to);
        }),
        fetchAllPages<LinkRow>((from, to) => {
          let query = client.from('affiliate_tracking_links').select('id,label,tracking_id,status,campaign_id,offer_id').eq('direction_id', directionId);
          if (workspaceMode && workspaceId) query = query.eq('workspace_id', workspaceId);
          return query.order('created_at', { ascending: false }).range(from, to);
        }),
        fetchAllPages<ExpenseRow>((from, to) => {
          let query = client.from('affiliate_expenses').select('id,amount,currency,status,occurred_on,expense_type,campaign_id').eq('direction_id', directionId);
          if (workspaceMode && workspaceId) query = query.eq('workspace_id', workspaceId);
          return query.order('occurred_on', { ascending: false }).range(from, to);
        }),
        fetchAllPages<PayoutRow>((from, to) => {
          let query = client.from('affiliate_payouts').select('id,amount,currency,status,paid_at,requested_at,created_at').eq('direction_id', directionId);
          if (workspaceMode && workspaceId) query = query.eq('workspace_id', workspaceId);
          return query.order('created_at', { ascending: false }).range(from, to);
        })
      ]);
      return { clicks, conversions, commissions, links, expenses, payouts };
    }
  });
}

function formatNumber(value: number, maximumFractionDigits = 0) {
  return new Intl.NumberFormat('ru-RU', { maximumFractionDigits }).format(value);
}
function formatMoneyByCurrency(rows: Array<{ amount: number | null; currency: string | null }>) {
  const totals = new Map<string, number>();
  rows.forEach(row => {
    if (row.amount === null || !Number.isFinite(Number(row.amount))) return;
    const currency = row.currency?.trim() || 'Валюта не указана';
    totals.set(currency, (totals.get(currency) ?? 0) + Number(row.amount));
  });
  if (!totals.size) return '—';
  return [...totals.entries()].map(([currency, amount]) => `${formatNumber(amount, 2)} ${currency}`).join(' · ');
}
function Metric({ label, value, hint }: { label: string; value: string; hint?: string }) {
  return <article className="monetization-metric"><span>{label}</span><strong>{value}</strong>{hint && <small>{hint}</small>}</article>;
}

export default function AffiliatePerformanceAnalytics({ directionId }: { directionId: string }) {
  const { data, isLoading, isError, error, dataUpdatedAt } = useAffiliatePerformance(directionId);
  const financeSummary = useMemo(() => data ? calculateAffiliateFinanceSummary(data.commissions, data.expenses) : [], [data]);
  const payoutReconciliation = useMemo(() => data ? reconcileAffiliatePayouts(data.payouts, data.commissions) : [], [data]);
  const financeAging = useMemo(() => data ? classifyAffiliateFinanceAging(data.commissions, data.payouts, new Date().toISOString().slice(0, 10)) : null, [data]);
  const metrics = useMemo(() => {
    if (!data) return null;
    const realClicks = data.clicks.filter(item => !item.is_test);
    const approvedConversions = data.conversions.filter(item => item.status === 'approved');
    const attributedConversions = data.conversions.filter(item => item.click_id !== null);
    const rate = realClicks.length ? approvedConversions.length / realClicks.length * 100 : 0;
    const bySource = new Map<string, number>();
    realClicks.forEach(item => {
      const source = item.source?.trim() || item.medium?.trim() || 'Источник не указан';
      bySource.set(source, (bySource.get(source) ?? 0) + 1);
    });
    return {
      realClicks,
      approvedConversions,
      attributedConversions,
      rate,
      bySource: [...bySource.entries()].sort((a, b) => b[1] - a[1]).slice(0, 6),
      linkClicks: data.links.map(link => ({
        ...link,
        clicks: realClicks.filter(click => click.click_ref === link.tracking_id).length
      }))
    };
  }, [data]);

  return <section className="monetization-panel" aria-labelledby="affiliate-performance-title">
    <div className="monetization-heading"><h3 id="affiliate-performance-title">Аналитика эффективности</h3><span>{isLoading ? 'Обновление…' : data ? 'Данные Supabase' : '—'}</span></div>
    {isLoading && <p role="status">Загружаем клики, конверсии и комиссии…</p>}
    {isError && <p role="alert">Не удалось загрузить аналитику. Проверьте доступ к данным выбранного направления. {error instanceof Error ? error.message : ''}</p>}
    {data && metrics && <>
      <div className="monetization-metrics-grid">
        <Metric label="Клики без тестовых" value={formatNumber(metrics.realClicks.length)} hint={`${formatNumber(data.clicks.length - metrics.realClicks.length)} тестовых исключено`}/>
        <Metric label="Конверсии" value={formatNumber(data.conversions.length)} hint={`${formatNumber(metrics.approvedConversions.length)} подтверждено`}/>
        <Metric label="Атрибутировано к клику" value={formatNumber(metrics.attributedConversions.length)} hint="Есть click_id в записи конверсии"/>
        <Metric label="CR подтверждённых" value={`${formatNumber(metrics.rate, 2)}%`} hint="Подтверждённые конверсии / реальные клики"/>
        <Metric label="Сумма конверсий" value={formatMoneyByCurrency(data.conversions.filter(row => row.status === 'approved'))} hint="Только статус approved; по валютам отдельно"/>
        <Metric label="Комиссии" value={formatMoneyByCurrency(data.commissions.filter(row => ['pending', 'approved', 'paid'].includes(row.status)))} hint="Учётная сумма, не выплата"/>
      </div>
      <h4>Финансовый результат по валютам</h4>
      {financeSummary.length ? <div className="monetization-table-wrap"><table className="monetization-table"><thead><tr><th>Валюта</th><th>Ожидает</th><th>Подтверждено</th><th>Получено</th><th>Расходы (нетто)</th><th>Денежный результат</th></tr></thead><tbody>
        {financeSummary.map(item => <tr key={item.currency}><td>{item.currency}</td><td>{formatMoneyByCurrency([{ amount: item.pendingCommissions, currency: item.currency }])}</td><td>{formatMoneyByCurrency([{ amount: item.approvedCommissions, currency: item.currency }])}</td><td>{formatMoneyByCurrency([{ amount: item.paidCommissions, currency: item.currency }])}</td><td>{formatMoneyByCurrency([{ amount: item.netIncurredExpenses, currency: item.currency }])}</td><td>{formatMoneyByCurrency([{ amount: item.cashResult, currency: item.currency }])}</td></tr>)}
      </tbody></table></div> : <p>Финансовых операций пока нет.</p>}
      <p className="affiliate-analytics-footnote">Подтверждённые комиссии не равны полученным деньгам. Денежный результат = комиссии со статусом paid минус понесённые расходы с учётом возвратов. Плановые расходы показаны отдельно в финансовом контракте. Валюты не конвертируются. Реестр выплат не прибавляется к комиссиям, чтобы исключить двойной учёт.</p>
      <h4>Сверка выплат с комиссиями</h4>
      {payoutReconciliation.length ? <div className="monetization-table-wrap"><table className="monetization-table"><thead><tr><th>Выплата</th><th>Статус</th><th>Сумма выплаты</th><th>Связанные комиссии</th><th>Разница</th><th>Проверка</th></tr></thead><tbody>
        {payoutReconciliation.map(item => <tr key={item.payoutId}><td>{item.payoutId.slice(0, 8)}</td><td>{data.payouts.find(payout => payout.id === item.payoutId)?.status ?? '—'}</td><td>{formatMoneyByCurrency([{ amount: item.payoutAmount, currency: item.payoutCurrency }])}</td><td>{item.linkedCommissionCount} · {item.linkedCommissionCurrency ? formatMoneyByCurrency([{ amount: item.linkedCommissionAmount, currency: item.linkedCommissionCurrency }]) : '—'}</td><td>{item.difference === null ? '—' : formatMoneyByCurrency([{ amount: item.difference, currency: item.payoutCurrency }])}</td><td>{({ matched: 'Совпадает', amount_mismatch: 'Расхождение суммы', currency_mismatch: 'Несовпадение валюты', unlinked: 'Нет связанных комиссий' } as const)[item.status]}</td></tr>)}
      </tbody></table></div> : <p>Записей выплат для сверки пока нет.</p>}
      <p className="affiliate-analytics-footnote">Сверка использует только явную связь affiliate_commissions.payout_id. Совпадение суммы или даты не считается доказательством связи. Статус «выплачена» сам по себе не подтверждает поступление денег на счёт.</p>
      <h4>Контроль сроков и просрочек</h4>
      {financeAging && <>
        <div className="monetization-metrics-grid">
          <Metric label="Просроченные комиссии" value={formatNumber(financeAging.commissions.filter(row => row.agingStatus === 'overdue').length)} hint="Pending; дата выплаты прошла"/>
          <Metric label="К выплате за 7 дней" value={formatNumber(financeAging.commissions.filter(row => row.agingStatus === 'due_soon').length)} hint="Pending; ближайшие 7 дней"/>
          <Metric label="Без срока выплаты" value={formatNumber(financeAging.commissions.filter(row => row.agingStatus === 'unscheduled').length)} hint="Требуется уточнить дату"/>
          <Metric label="Задержанные выплаты" value={formatNumber(financeAging.payouts.filter(row => row.agingStatus === 'overdue').length)} hint="Pending/processing от 7 дней"/>
        </div>
        {financeAging.commissions.some(row => ['overdue', 'due_soon', 'unscheduled'].includes(row.agingStatus)) ? <div className="monetization-table-wrap"><table className="monetization-table"><thead><tr><th>Комиссия</th><th>Сумма</th><th>Ожидаемая дата</th><th>Контроль</th></tr></thead><tbody>
          {financeAging.commissions.filter(row => ['overdue', 'due_soon', 'unscheduled'].includes(row.agingStatus)).map(row => <tr key={row.id}><td>{row.id.slice(0, 8)}</td><td>{formatMoneyByCurrency([{ amount: row.amount, currency: row.currency }])}</td><td>{row.expected_payout_at ?? 'Не задана'}</td><td>{row.agingStatus === 'overdue' ? `Просрочена на ${Math.abs(row.daysUntilDue ?? 0)} дн.` : row.agingStatus === 'due_soon' ? `Осталось ${row.daysUntilDue} дн.` : 'Уточнить срок'}</td></tr>)}
        </tbody></table></div> : <p>Нет pending-комиссий с проблемными или близкими сроками.</p>}
        {financeAging.payouts.some(row => row.agingStatus === 'overdue') && <div className="monetization-table-wrap"><table className="monetization-table"><thead><tr><th>Выплата</th><th>Сумма</th><th>Запрошена</th><th>Возраст</th><th>Статус</th></tr></thead><tbody>
          {financeAging.payouts.filter(row => row.agingStatus === 'overdue').map(row => <tr key={row.id}><td>{row.id.slice(0, 8)}</td><td>{formatMoneyByCurrency([{ amount: row.amount, currency: row.currency }])}</td><td>{row.requested_at ? new Date(row.requested_at).toLocaleDateString('ru-RU') : new Date(row.created_at).toLocaleDateString('ru-RU')}</td><td>{row.ageDays} дн.</td><td>{row.status}</td></tr>)}
        </tbody></table></div>}
      </>}
      <p className="affiliate-analytics-footnote">Пороговые значения: комиссии — дата выплаты раньше текущей UTC-даты или в ближайшие 7 дней; выплаты pending/processing — от 7 календарных дней с даты запроса (или создания). Это сигналы для ручной проверки, а не автоматическое изменение статуса или подтверждение поступления средств.</p>
      <div className="affiliate-analytics-columns">
        <div><h4>Источники кликов</h4>
          {metrics.bySource.length ? <ul className="affiliate-analytics-list">{metrics.bySource.map(([source, count]) => <li key={source}><span>{source}</span><strong>{formatNumber(count)}</strong></li>)}</ul> : <p>Событий клика пока нет.</p>}
        </div>
        <div><h4>Клики по ссылкам</h4>
          {metrics.linkClicks.length ? <ul className="affiliate-analytics-list">{metrics.linkClicks.slice(0, 6).map(link => <li key={link.id}><span>{link.label} <small>· {link.status}</small></span><strong>{formatNumber(link.clicks)}</strong></li>)}</ul> : <p>Tracking-ссылок пока нет.</p>}
          <small>Сопоставление со ссылкой выполняется по точному совпадению click_ref и tracking_id; это best-effort связь, а не гарантированная атрибуция. Несопоставленные события остаются в общей статистике кликов.</small>
        </div>
      </div>
      <h4>Последние конверсии</h4>
      {data.conversions.length ? <div className="monetization-table-wrap"><table className="monetization-table"><thead><tr><th>Дата</th><th>Тип</th><th>Статус</th><th>Атрибуция</th><th>Сумма</th></tr></thead><tbody>
        {data.conversions.slice(0, 10).map(row => <tr key={row.id}><td>{new Date(row.occurred_at).toLocaleString('ru-RU')}</td><td>{row.conversion_type}</td><td><span className="monetization-status">{row.status}</span></td><td>{row.click_id ? 'По click_id' : 'Не привязана'}</td><td>{row.amount === null ? '—' : formatMoneyByCurrency([{ amount: row.amount, currency: row.currency }])}</td></tr>)}
      </tbody></table></div> : <p>Конверсий пока нет.</p>}
      <p className="affiliate-analytics-footnote">Показатели обновляются при открытии и возвращении во вкладку. Последнее обновление: {dataUpdatedAt ? new Date(dataUpdatedAt).toLocaleString('ru-RU') : '—'}. Исторические записи не изменяются; тестовые клики исключены из CR и источников.</p>
    </>}
  </section>;
}
