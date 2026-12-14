import { describe, expect, it } from 'vitest';
import {
  buildPublicTrackingUrl,
  isSafeAffiliateDestination,
  resolveProviderClickIdParameter,
} from './affiliateTrackingUrl';

describe('affiliate tracking URL helpers', () => {
  it('builds the public /r?tid URL from a configured HTTPS ingress', () => {
    expect(buildPublicTrackingUrl(
      '550e8400-e29b-41d4-a716-446655440000',
      'https://kapay-click.example.workers.dev',
    )).toBe('https://kapay-click.example.workers.dev/r?tid=550e8400-e29b-41d4-a716-446655440000');
  });

  it('returns null when public ingress is not configured', () => {
    expect(buildPublicTrackingUrl('550e8400-e29b-41d4-a716-446655440000', '')).toBeNull();
    expect(buildPublicTrackingUrl('550e8400-e29b-41d4-a716-446655440000', null)).toBeNull();
  });

  it('rejects insecure, credentialed or query-bearing ingress URLs', () => {
    expect(() => buildPublicTrackingUrl('550e8400-e29b-41d4-a716-446655440000', 'http://click.example/r')).toThrow();
    expect(() => buildPublicTrackingUrl('550e8400-e29b-41d4-a716-446655440000', 'https://user:pass@click.example/r')).toThrow();
    expect(() => buildPublicTrackingUrl('550e8400-e29b-41d4-a716-446655440000', 'https://click.example/r?token=secret')).toThrow();
  });

  it('uses SubID4 only for standard Admitad network links', () => {
    expect(resolveProviderClickIdParameter(
      'admitad',
      'https://ad.admitad.com/g/abcdef0123456789/?subid=content',
    )).toEqual({ ok: true, clickIdParameter: 'subid4' });
    expect(resolveProviderClickIdParameter(
      'admitad',
      'https://merchant.example/product?admitad_uid=d__91201',
    )).toEqual({ ok: false, reason: 'admitad_standard_link_required' });
    expect(resolveProviderClickIdParameter(
      'admitad',
      'https://ad.admitad.com/other/abcdef/',
    )).toEqual({ ok: false, reason: 'admitad_standard_link_required' });
  });

  it('does not pretend unsupported providers have a verified click ID adapter', () => {
    expect(resolveProviderClickIdParameter('awin', 'https://example.com')).toEqual({
      ok: false,
      reason: 'provider_not_supported',
    });
  });

  it('accepts only HTTPS affiliate destinations without embedded credentials', () => {
    expect(isSafeAffiliateDestination('https://merchant.example/product')).toBe(true);
    expect(isSafeAffiliateDestination('http://merchant.example/product')).toBe(false);
    expect(isSafeAffiliateDestination('https://user:pass@merchant.example/product')).toBe(false);
  });
});
