import { useMemo, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import type { SupabaseClient } from '@supabase/supabase-js';
import { getSupabaseClient } from '../../integrations/supabase/client';
import { useAuth } from '../auth/AuthProvider';

type DemoWorkspace = {
  id: string;
  owner_id: string;
  template_id: string;
  template_version: string;
  registered_at: string;
  assigned_at: string;
  name: string;
  scenario: Record<string, unknown>;
};
type DemoRecord = {
  id: string;
  category: string;
  record_key: string;
  title: string;
  status: string;
  description: string;
  payload: Record<string, unknown>;
  relationships: Record<string, string>;
  sort_order: number;
};
type DemoBundle = { workspace: DemoWorkspace | null; records: DemoRecord[] };

const categoryLabels: Record<string, string> = {
  accounts: 'CRM · Компании',
  contacts: 'CRM · Контакты',
  leads: 'Продажи · Лиды',
  opportunities: 'Продажи · Сделки',
  tasks: 'Операции · Задачи',
  projects: 'Операции · Проекты',
  activities: 'Операции · Активности',
  offers: 'Монетизация · Офферы',
  advertisers: 'Монетизация · Рекламодатели',
  campaigns: 'Монетизация · Кампании',
  tracking: 'Монетизация · Tracking-ссылки',
  applications: 'Монетизация · Партнёрские заявки',
  content: 'Монетизация · Контент',
  clicks: 'Аналитика · Клики',
  conversions: 'Аналитика · Конверсии',
  commissions: 'Финансы · Комиссии',
  payouts: 'Финансы · Выплаты'
};

const money = (value: unknown, currency: unknown = 'RUB') => {
  const amount = Number(value);
  if (!Number.isFinite(amount)) return null;
  return new Intl.NumberFormat('ru-RU', { maximumFractionDigits: 2 }).format(amount) + ' ' + String(currency || 'RUB');
};
const formatDate = (value: string) => new Intl.DateTimeFormat('ru-RU', { dateStyle: 'medium', timeStyle: 'short' }).format(new Date(value));

export default function DemoDataWorkspace() {
  const { user } = useAuth();
  const queryClient = useQueryClient();
  const [confirmDelete, setConfirmDelete] = useState(false);
  // The snapshot tables and RPC are introduced by the accompanying isolated migration.
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  const client = getSupabaseClient() as SupabaseClient<any>;

  const { data, isLoading, isError, error } = useQuery({
    queryKey: ['demo-workspace', user?.id],
    enabled: Boolean(user),
    queryFn: async (): Promise<DemoBundle> => {
      const { data: bundle, error: bundleError } = await client.rpc('get_demo_workspace_bundle');
      if (bundleError) throw bundleError;
      return (bundle ?? { workspace: null, records: [] }) as DemoBundle;
    }
  });

  const removeMutation = useMutation({
    mutationFn: async () => {
      const { error: deleteError } = await client.from('demo_workspaces').delete().eq('owner_id', user!.id);
      if (deleteError) throw deleteError;
    },
    onSuccess: async () => {
      setConfirmDelete(false);
      await queryClient.invalidateQueries({ queryKey: ['demo-workspace', user?.id] });
    }
  });

  const restoreMutation = useMutation({
    mutationFn: async () => {
      const { error: restoreError } = await client.rpc('restore_demo_workspace');
      if (restoreError) throw restoreError;
    },
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ['demo-workspace', user?.id] });
    }
  });

  const groups = useMemo(() => {
    const map = new Map<string, DemoRecord[]>();
    for (const record of data?.records ?? []) {
      const current = map.get(record.category) ?? [];
      current.push(record);
      map.set(record.category, current);
    }
    return [...map.entries()];
  }, [data?.records]);

  if (isLoading) return <section className="demo-workspace"><p role="status">Загружаем демонстрационный сценарий…</p></section>;
  if (isError) return <section className="demo-workspace"><p role="alert">Не удалось загрузить демо-пространство: {error instanceof Error ? error.message : 'ошибка запроса'}</p></section>;

  const scenario = data?.workspace?.scenario ?? {};
  const hasWorkspace = Boolean(data?.workspace);
  const busy = removeMutation.isPending || restoreMutation.isPending;

  return (
    <section className="demo-workspace" aria-labelledby="demo-data-title">
      <div className="demo-warning" role="note">
        <strong>ЭТАЛОННЫЙ ДЕМО-СЦЕНАРИЙ · ПЕРСОНАЛЬНАЯ ПРИВЯЗКА</strong>
        <p>Система хранит один общий версионируемый эталонный набор и выдаёт аккаунту ссылку на его версию. Сущности не копируются при каждой регистрации. Рабочие данные, реальные события аналитики и финансовый учёт полностью отделены. Демонстрация доступна только для чтения.</p>
      </div>

      {hasWorkspace ? (
        <>
          <header className="demo-scenario-header">
            <div><p className="eyebrow">Сквозной сценарий · версия {data!.workspace!.template_version}</p><h2>{data!.workspace!.name}</h2><p>От первого контакта до модельного финансового результата.</p><p className="demo-date">Регистрация аккаунта: {formatDate(data!.workspace!.registered_at)} · Назначение сценария: {formatDate(data!.workspace!.assigned_at)}</p></div>
            <span className="demo-status">{data?.records.length ?? 0} эталонных сущностей</span>
          </header>

          <div className="demo-summary">
            <div><span>Категорий</span><strong>{groups.length}</strong></div>
            <div><span>Эталонных записей</span><strong>{data?.records.length ?? 0}</strong></div>
            <div><span>Копий на аккаунт</span><strong>0</strong></div>
          </div>

          <section className="demo-profit-panel" aria-labelledby="demo-profit-title">
            <div><p className="eyebrow">Модельная экономика · RUB</p><h3 id="demo-profit-title">Потенциальный результат сценария</h3><p>{String(scenario.disclaimer ?? '')}</p></div>
            <div className="demo-profit-grid">
              <div><span>Клики</span><strong>{String(scenario.clicks ?? 0)}</strong></div>
              <div><span>Конверсии</span><strong>{String(scenario.conversions ?? 0)}</strong></div>
              <div><span>CR</span><strong>{String(scenario.conversion_rate_percent ?? 0)}%</strong></div>
              <div><span>Ценность конверсий</span><strong>{money(scenario.conversion_value)}</strong></div>
              <div><span>Комиссия</span><strong>{money(scenario.commission_potential)}</strong></div>
              <div><span>Условные расходы</span><strong>{money(scenario.traffic_cost)}</strong></div>
              <div className="demo-profit-result"><span>Модельный результат</span><strong>{money(scenario.net_potential)}</strong></div>
            </div>
            <p className="demo-formula">{String(scenario.formula ?? '')}</p>
          </section>

          <section className="demo-flow" aria-label="Связи демонстрационного сценария">
            <span>Компания и контакт</span><b>→</b><span>Лид и сделка</span><b>→</b><span>Оффер и кампания</span><b>→</b><span>Tracking и клик</span><b>→</b><span>Конверсия</span><b>→</b><span>Комиссия и прогноз</span>
          </section>

          {groups.map(([category, records]) => (
            <section className="demo-category" key={category} aria-labelledby={`demo-${category}`}>
              <div className="demo-category-heading"><h3 id={`demo-${category}`}>{categoryLabels[category] ?? category}</h3><span>{records.length} эталонная запись</span></div>
              <div className="demo-table-wrap">
                <table className="demo-table">
                  <thead><tr><th>Ключ</th><th>Наименование</th><th>Статус</th><th>Описание</th><th>Связи</th></tr></thead>
                  <tbody>{records.map(record => (
                    <tr key={record.id}>
                      <td><code>{record.record_key}</code></td>
                      <td>{record.title}</td>
                      <td><span className="demo-status">{record.status}</span></td>
                      <td>{record.description}</td>
                      <td>{Object.entries(record.relationships ?? {}).map(([label, key]) => `${label}: ${key}`).join(' · ') || '—'}</td>
                    </tr>
                  ))}</tbody>
                </table>
              </div>
            </section>
          ))}

          <div className="demo-actions">
            {confirmDelete ? <><span>Удалить только персональную привязку этого аккаунта?</span><button type="button" className="danger-button" disabled={busy} onClick={() => removeMutation.mutate()}>{busy ? 'Удаление…' : 'Подтвердить удаление'}</button><button type="button" className="secondary-button" onClick={() => setConfirmDelete(false)}>Отмена</button></> : <button type="button" className="secondary-button" disabled={busy} onClick={() => setConfirmDelete(true)}>Скрыть демо-данные в этом аккаунте</button>}
            {removeMutation.isError && <p role="alert">Не удалось удалить персональную привязку.</p>}
          </div>
        </>
      ) : (
        <div className="demo-empty">
          <h2>Демонстрация отключена для аккаунта</h2>
          <p>Можно подключить актуальную опубликованную версию сценария. Это создаст только персональную привязку, без копирования сущностей.</p>
          <button type="button" disabled={busy} onClick={() => restoreMutation.mutate()}>{restoreMutation.isPending ? 'Подключаем…' : 'Подключить демо-сценарий'}</button>
          {restoreMutation.isError && <p role="alert">Не удалось подключить сценарий. Проверьте, применена ли миграция базы данных.</p>}
        </div>
      )}
    </section>
  );
}
