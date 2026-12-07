import {
  buildAffiliateClickRow,
  type AffiliateTrackingLinkContext,
} from "../_shared/affiliate-click-core.ts";

Deno.test("click payload carries the tracking link identity required by the DB trigger", () => {
  const link: AffiliateTrackingLinkContext = {
    id: "tracking-link-123",
    direction_id: "direction-1",
    campaign_id: "campaign-1",
    offer_id: "offer-1",
    source: "newsletter",
    medium: "email",
    campaign: "winter-launch",
    content: "hero",
    term: "automation",
  };

  const row = buildAffiliateClickRow(link, {
    clickRef: "opaque-click-ref",
    countryHeader: "id",
    userAgent: "Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X)",
    referer: "https://publisher.example/articles/42?private=discard-me",
  });

  if (row.tracking_link_id !== link.id) {
    throw new Error("tracking_link_id must match the resolved active link");
  }
  if (row.click_ref !== "opaque-click-ref") throw new Error("click_ref missing");
  if (row.workspace_id !== undefined) throw new Error("workspace_id must be derived by the database");
  if (row.device_type !== "tablet") throw new Error("tablet detection failed");
  if (row.country_code !== "ID") throw new Error("country code normalization failed");
  if (row.referrer_host !== "publisher.example") throw new Error("referrer host was not normalized");
  if (row.landing_path !== "/articles/42") throw new Error("landing path must exclude query parameters");
  if (row.is_test !== false) throw new Error("production click must not be marked as a test");
});

Deno.test("malformed referrer and country metadata are discarded", () => {
  const row = buildAffiliateClickRow(
    { id: "tracking-link-456", direction_id: "direction-2" },
    {
      clickRef: "another-click-ref",
      countryHeader: "unknown",
      userAgent: "Mozilla/5.0",
      referer: "not a valid URL",
    },
  );

  if (row.referrer_host !== null || row.landing_path !== null) {
    throw new Error("malformed referrer must be discarded");
  }
  if (row.country_code !== null) throw new Error("invalid country code must be discarded");
  if (row.device_type !== "desktop") throw new Error("desktop fallback failed");
});

Deno.test("incomplete click context is rejected before database write", () => {
  let rejected = false;
  try {
    buildAffiliateClickRow(
      { id: "", direction_id: "direction-3" },
      { clickRef: "click-ref" },
    );
  } catch {
    rejected = true;
  }
  if (!rejected) throw new Error("incomplete click context must be rejected");
});
