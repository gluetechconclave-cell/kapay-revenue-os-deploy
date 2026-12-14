import { describe, expect, it } from 'vitest';
import {
  assertAffiliateWorkspaceScope,
  assertAffiliateCatalogRead,
  isAffiliateTableBrowserWritable,
  isAffiliateTableWorkspaceScoped
} from './affiliateWorkspaceDataContract';

describe('affiliate workspace data contract', () => {
  it('allows tenant-scoped campaign, content, tracking and event reads', () => {
    for (const table of [
      'affiliate_workspace_offers',
      'affiliate_campaigns',
      'affiliate_content',
      'affiliate_tracking_links',
      'affiliate_clicks',
      'affiliate_conversions'
    ]) {
      expect(isAffiliateTableWorkspaceScoped(table)).toBe(true);
      expect(() => assertAffiliateWorkspaceScope(table, true, 'workspace-a')).not.toThrow();
    }
  });

  it('keeps click and conversion events server-write-only', () => {
    for (const table of ['affiliate_clicks', 'affiliate_conversions']) {
      expect(isAffiliateTableBrowserWritable(table)).toBe(false);
      expect(() => assertAffiliateWorkspaceScope(table, true, 'workspace-a', 'write'))
        .toThrow('разрешена только серверному обработчику событий');
    }
  });

  it('allows browser writes only to workspace-owned operational tables', () => {
    for (const table of ['affiliate_workspace_offers', 'affiliate_campaigns', 'affiliate_content', 'affiliate_tracking_links']) {
      expect(isAffiliateTableBrowserWritable(table)).toBe(true);
      expect(() => assertAffiliateWorkspaceScope(table, true, 'workspace-a', 'write')).not.toThrow();
    }
  });

  it('keeps the shared catalogue read-only and outside tenant row filtering', () => {
    expect(isAffiliateTableWorkspaceScoped('affiliate_catalog_offers')).toBe(false);
    expect(isAffiliateTableBrowserWritable('affiliate_catalog_offers')).toBe(false);
    expect(() => assertAffiliateCatalogRead('affiliate_catalog_offers', 'read')).not.toThrow();
    expect(() => assertAffiliateCatalogRead('affiliate_catalog_offers', 'write'))
      .toThrow('доступен только для чтения');
  });

  it('does not change legacy single-direction mode', () => {
    expect(() => assertAffiliateWorkspaceScope('affiliate_offers', false, null)).not.toThrow();
  });

  it('requires an active workspace when workspace mode is enabled', () => {
    expect(() => assertAffiliateWorkspaceScope('affiliate_campaigns', true, null))
      .toThrow('Не выбрана активная рабочая область.');
  });

  it('fails closed for tables without a tenant ownership contract', () => {
    expect(() => assertAffiliateWorkspaceScope('affiliate_applications', true, 'workspace-a'))
      .toThrow('ещё не переведена на workspace-доступ');
    expect(() => assertAffiliateWorkspaceScope('affiliate_offers', true, 'workspace-a', 'write'))
      .toThrow('ещё не переведена на workspace-доступ');
  });
});
