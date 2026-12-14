const TRACKING_ID_PATTERN = /^[A-Za-z0-9_-]{8,120}$/;

export type ProviderClickIdResult =
  | { ok: true; clickIdParameter: 'subid4' }
  | { ok: false; reason: 'provider_not_supported' | 'admitad_standard_link_required' };

export function buildPublicTrackingUrl(trackingId: string, ingressBaseUrl?: string | null): string | null {
  if (!ingressBaseUrl) return null;
  if (!TRACKING_ID_PATTERN.test(trackingId)) throw new Error('tracking_id_invalid');

  let base: URL;
  try {
    base = new URL(ingressBaseUrl);
  } catch {
    throw new Error('affiliate_ingress_url_invalid');
  }

  if (
    base.protocol !== 'https:' ||
    !base.hostname ||
    base.username ||
    base.password ||
    base.search ||
    base.hash ||
    (base.pathname !== '/' && base.pathname !== '/r')
  ) {
    throw new Error('affiliate_ingress_url_invalid');
  }

  const trackingUrl = new URL('/r', base.origin);
  trackingUrl.searchParams.set('tid', trackingId);
  return trackingUrl.toString();
}

export function resolveProviderClickIdParameter(
  providerId: string | null | undefined,
  destinationUrl: string,
): ProviderClickIdResult {
  if (providerId !== 'admitad') return { ok: false, reason: 'provider_not_supported' };

  let destination: URL;
  try {
    destination = new URL(destinationUrl);
  } catch {
    return { ok: false, reason: 'admitad_standard_link_required' };
  }

  if (
    destination.protocol !== 'https:' ||
    destination.hostname !== 'ad.admitad.com' ||
    !/^\/(?:g|goto)\//.test(destination.pathname) ||
    destination.username ||
    destination.password
  ) {
    return { ok: false, reason: 'admitad_standard_link_required' };
  }

  return { ok: true, clickIdParameter: 'subid4' };
}

export function isSafeAffiliateDestination(destinationUrl: string): boolean {
  try {
    const url = new URL(destinationUrl);
    return url.protocol === 'https:' && !url.username && !url.password;
  } catch {
    return false;
  }
}
