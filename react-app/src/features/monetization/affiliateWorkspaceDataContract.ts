const workspaceScopedAffiliateTables = new Set([
  'affiliate_campaigns',
  'affiliate_content',
  'affiliate_tracking_links'
]);

/**
 * Fail closed for affiliate tables whose tenant ownership contract is not
 * implemented yet. Client-side checks are defense-in-depth; database RLS
 * remains authoritative.
 */
export function assertAffiliateWorkspaceScope(
  table: string,
  workspaceMode: boolean,
  workspaceId: string | null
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
}

export function isAffiliateTableWorkspaceScoped(table: string): boolean {
  return workspaceScopedAffiliateTables.has(table);
}
