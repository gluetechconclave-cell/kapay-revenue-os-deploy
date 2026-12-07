import { describe, expect, it } from 'vitest';
import {
  assertAffiliateWorkspaceScope,
  isAffiliateTableWorkspaceScoped
} from './affiliateWorkspaceDataContract';

describe('affiliate workspace data contract', () => {
  it('allows only campaign, content and tracking-link tables in workspace mode', () => {
    expect(isAffiliateTableWorkspaceScoped('affiliate_campaigns')).toBe(true);
    expect(isAffiliateTableWorkspaceScoped('affiliate_content')).toBe(true);
    expect(isAffiliateTableWorkspaceScoped('affiliate_tracking_links')).toBe(true);
    expect(isAffiliateTableWorkspaceScoped('affiliate_clicks')).toBe(false);
    expect(isAffiliateTableWorkspaceScoped('affiliate_applications')).toBe(false);
    expect(isAffiliateTableWorkspaceScoped('affiliate_offers')).toBe(false);
  });

  it('does not change legacy single-direction mode', () => {
    expect(() => assertAffiliateWorkspaceScope('affiliate_offers', false, null)).not.toThrow();
  });

  it('requires an active workspace when workspace mode is enabled', () => {
    expect(() => assertAffiliateWorkspaceScope('affiliate_campaigns', true, null))
      .toThrow('Не выбрана активная рабочая область.');
  });

  it('fails closed for tables without a tenant ownership contract', () => {
    expect(() => assertAffiliateWorkspaceScope('affiliate_clicks', true, 'workspace-a'))
      .toThrow('ещё не переведена на workspace-доступ');
    expect(() => assertAffiliateWorkspaceScope('affiliate_applications', true, 'workspace-a'))
      .toThrow('ещё не переведена на workspace-доступ');
  });

  it('allows tenant-scoped campaign/content/tracking-link operations', () => {
    expect(() => assertAffiliateWorkspaceScope('affiliate_campaigns', true, 'workspace-a')).not.toThrow();
    expect(() => assertAffiliateWorkspaceScope('affiliate_content', true, 'workspace-a')).not.toThrow();
    expect(() => assertAffiliateWorkspaceScope('affiliate_tracking_links', true, 'workspace-a')).not.toThrow();
  });
});
