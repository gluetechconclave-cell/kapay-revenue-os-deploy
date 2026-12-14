const workspaceScopedAffiliateTables = new Set([
  'affiliate_workspace_offers',
  'affiliate_campaigns',
  'affiliate_content',
  'affiliate_tracking_links',
  'affiliate_clicks',
  'affiliate_conversions'
]);

const browserWritableAffiliateTables = new Set([
  'affiliate_workspace_offers',
  'affiliate_campaigns',
  'affiliate_content',
  'affiliate_tracking_links'
]);

/**
 * Fail closed for affiliate tables without a tenant contract.
 * Event tables are read-only from the browser; ingestion is server-side only.
 */
export function assertAffiliateWorkspaceScope(
  table: string,
  workspaceMode: boolean,
  workspaceId: string | null,
  operation: 'read' | 'write' = 'read'
): void {
  if (!workspaceMode) return;
  if (!workspaceId) {
    throw new Error('Не выбрана активная рабочая область.');
  }
  if (!workspaceScopedAffiliateTables.has(table)) {
    throw new Error(
      `Таблица ${table} ещё не переведена на workspace-доступ. Операция заблокирована.`
    );
  }
  if (operation === 'write' && !browserWritableAffiliateTables.has(table)) {
    throw new Error(
      `Запись в ${table} разрешена только серверному обработчику событий.`
    );
  }
}

export function isAffiliateTableWorkspaceScoped(table: string): boolean {
  return workspaceScopedAffiliateTables.has(table);
}

export function isAffiliateTableBrowserWritable(table: string): boolean {
  return browserWritableAffiliateTables.has(table);
}

/** Shared catalogue rows are readable only when published by the trusted catalog process. */
export function assertAffiliateCatalogRead(table: string, operation: 'read' | 'write' = 'read'): void {
  if (table !== 'affiliate_catalog_offers' || operation !== 'read') {
    throw new Error('Общий affiliate-каталог доступен только для чтения.');
  }
}
