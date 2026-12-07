export type AffiliateTrackingLinkContext = {
  id: string;
  direction_id: string;
  campaign_id?: string | null;
  offer_id?: string | null;
  source?: string | null;
  medium?: string | null;
  campaign?: string | null;
  content?: string | null;
  term?: string | null;
};

export type AffiliateClickMetadata = {
  clickRef: string;
  countryHeader?: string | null;
  userAgent?: string | null;
  referer?: string | null;
};

const clip = (value: string | null | undefined, max: number): string | null => {
  if (!value) return null;
  const normalized = value.trim().slice(0, max);
  return normalized || null;
};

export function buildAffiliateClickRow(
  link: AffiliateTrackingLinkContext,
  metadata: AffiliateClickMetadata,
) {
  if (!link.id || !link.direction_id || !metadata.clickRef) {
    throw new Error("affiliate_click_context_incomplete");
  }

  let referrerHost: string | null = null;
  let landingPath: string | null = null;
  if (metadata.referer) {
    try {
      const referrer = new URL(metadata.referer);
      referrerHost = clip(referrer.hostname, 120);
      landingPath = clip(referrer.pathname, 300);
    } catch {
      // Malformed referrer metadata is discarded.
    }
  }

  const userAgent = metadata.userAgent || "";
  const deviceType = /tablet|ipad/i.test(userAgent)
    ? "tablet"
    : /mobile|android|iphone/i.test(userAgent) ? "mobile" : "desktop";
  const country = (metadata.countryHeader || "").trim().toUpperCase();

  return {
    tracking_link_id: link.id,
    direction_id: link.direction_id,
    campaign_id: link.campaign_id || null,
    offer_id: link.offer_id || null,
    click_ref: metadata.clickRef,
    source: clip(link.source, 120),
    medium: clip(link.medium, 120),
    campaign: clip(link.campaign, 160),
    content: clip(link.content, 160),
    term: clip(link.term, 160),
    country_code: /^[A-Z]{2}$/.test(country) ? country : null,
    device_type: deviceType,
    landing_path: landingPath,
    referrer_host: referrerHost,
    is_test: false,
  };
}
