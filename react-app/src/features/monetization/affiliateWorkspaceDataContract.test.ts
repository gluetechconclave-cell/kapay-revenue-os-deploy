import { describe, expect, it } from 'vitest';
import {
  assertAffiliateWorkspaceScope,
  isAffiliateTableBrowserWritable,
  isAffiliateTableWorkspaceScoped
} from './affiliateWorkspaceDataContract';

describe('affiliate workspace data contract', () => {
  it('allows tenant-scoped campaign, content, tracking and event reads', () => {
    for (const table of [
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
    for (const table of ['affiliate_campaigns', 'affiliate_content', 'affiliate_tracking_links']) {
      expect(isAffiliateTableBrowserWritable(table)).toBe(true);
      expect(() => assertAffiliateWorkspaceScope(table, true, 'workspace-a', 'write')).not.toThrow();
    }
  });

  it('does not change legacy single-direction mode', () => {
    expect(() => assertAffiliateWorkspaceScope('affiliate_offers', false, null)).not.toThrow();
  });

  it('blocks finance and personal payout tables until tenant ownership is approved', () => {
    for (const table of ['affiliate_advertisers', 'affiliate_offers', 'affiliate_applications', 'affiliate_programs', 'affiliate_networks', 'affiliate_commissions', 'affiliate_payouts', 'affiliate_expenses']) {
      expect(() => assertAffiliateWorkspaceScope(table, true, 'workspace-a'))
        .toThrow('ещё не переведена на workspace-доступ');
    }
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
