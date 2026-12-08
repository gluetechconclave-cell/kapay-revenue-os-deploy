import { useEffect, useMemo, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { useWorkspace } from './WorkspaceProvider';
import {
  AUDIT_EVENT_LABELS, listWorkspaceAuditEvents, visibleAuditDomains,
  type AuditDomain, type WorkspaceAuditEvent
} from './workspaceAuditApi';

const DOMAIN_LABELS: Record<AuditDomain, string> = {
  operations: 'Операции',
  finance: 'Финансы',
  security: 'Безопасность'
};

function eventAmount(event: WorkspaceAuditEvent): string | null {
  if (event.event_domain !== 'finance' || event.amount_before === null && event.amount_after === null) return null;
  const currency = event.currency ?? '—';
  const format = (value: number | null) => value === null
    ? '—'
    : new Intl.NumberFormat('ru-RU', { maximumFractionDigits: 2 }).format(Number(value));
  return `${format(event.amount_before)} → ${format(event.amount_after)} ${currency}`;
}

export default function WorkspaceAuditPanel() {
  const { activeWorkspace, can } = useWorkspace();
  const [selectedDomain, setSelectedDomain] = useState<AuditDomain | 'all'>('all');
  const [page, setPage] = useState(0);
  const enabled = import.meta.env.VITE_ENABLE_WORKSPACE_AUDIT_UI === 'true';
  const workspaceId = activeWorkspace?.workspace_id ?? '';
  const domains = useMemo(() => visibleAuditDomains(can), [can]);
  const query = useQuery({
    queryKey: ['workspace-audit-events', workspaceId, domains, selectedDomain, page],
    enabled: Boolean(enabled && workspaceId && domains.length > 0),
    queryFn: () => listWorkspaceAuditEvents(workspaceId, domains, selectedDomain, page),
    staleTime: 15_000
  });

  useEffect(() => { setPage(0); setSelectedDomain('all'); }, [workspaceId]);
  useEffect(() => { setPage(0); }, [selectedDomain]);

  if (!enabled) {
    return <section className="workspace-audit"><h2>Журнал аудита</h2><p role="status">Интерфейс подготовлен, но выключен до установки таблицы workspace_audit_events, проверки RLS и запуска доверенных производителей событий в staging.</p></section>;
  }
  if (!activeWorkspace || domains.length === 0) {
    return <section className="workspace-audit"><h2>Журнал аудита</h2><p role="alert">Для вашей роли журнал аудита недоступен.</p></section>;
  }

  const events = query.data ?? [];
  return (
    <section className="workspace-audit" aria-labelledby="workspace-audit-title">
      <div className="workspace-audit-heading">
        <div><p className="eyebrow">Контроль и прозрачность</p><h2 id="workspace-audit-title">Журнал аудита</h2></div>
        <div className="workspace-audit-controls">
          <label>Раздел<select value={selectedDomain} onChange={(event) => setSelectedDomain(event.target.value as AuditDomain | 'all')}>
            <option value="all">Все доступные</option>
            {domains.map((domain) => <option key={domain} value={domain}>{DOMAIN_LABELS[domain]}</option>)}
          </select></label>
          <button type="button" className="secondary-button" onClick={() => void query.refetch()} disabled={query.isFetching}>Обновить</button>
        </div>
      </div>
      <p className="workspace-audit-note">Показываются только события текущей рабочей области и домены, разрешённые вашей ролью. Журнал доступен только для чтения.</p>
      {query.isLoading && <p role="status">Загружаем события…</p>}
      {query.isError && <p role="alert">Журнал пока недоступен. Проверьте staging-миграцию, RLS и подключение производителей событий.</p>}
      {!query.isLoading && !query.isError && events.length === 0 && <p>Событий пока нет или они ещё не записываются доверенными серверными процессами.</p>}
      {!!events.length && <div className="workspace-audit-list">
        {events.map((event) => <article className="workspace-audit-event" key={event.id}>
          <div className="workspace-audit-event-top">
            <strong>{AUDIT_EVENT_LABELS[event.event_type] ?? 'Событие системы'}</strong>
            <time dateTime={event.created_at}>{new Intl.DateTimeFormat('ru-RU', { dateStyle: 'short', timeStyle: 'short' }).format(new Date(event.created_at))}</time>
          </div>
          <div className="workspace-audit-event-meta">
            <span>{DOMAIN_LABELS[event.event_domain]}</span>
            <span>{event.entity_table}{event.entity_id ? ` · …${event.entity_id.slice(-8)}` : ''}</span>
          </div>
          {(event.status_before || event.status_after) && <p className="workspace-audit-delta">Статус: {event.status_before ?? '—'} → {event.status_after ?? '—'}</p>}
          {eventAmount(event) && <p className="workspace-audit-delta">Сумма: {eventAmount(event)}</p>}
        </article>)}
      </div>}
      <div className="workspace-audit-pagination">
        <button type="button" className="secondary-button" onClick={() => setPage((value) => Math.max(0, value - 1))} disabled={page === 0 || query.isFetching}>Назад</button>
        <span>Страница {page + 1}</span>
        <button type="button" className="secondary-button" onClick={() => setPage((value) => value + 1)} disabled={events.length < 100 || query.isFetching}>Далее</button>
      </div>
    </section>
  );
}
