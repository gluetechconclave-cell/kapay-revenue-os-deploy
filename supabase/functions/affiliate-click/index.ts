import { buildAffiliateClickRow } from "../_shared/affiliate-click-core.ts";
import { verifyAffiliateGatewayRequest } from "../_shared/affiliate-gateway-auth.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "https://kapay-revenue-os.pages.dev",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Access-Control-Allow-Headers": "content-type",
  "Cache-Control": "no-store",
  "Referrer-Policy": "no-referrer",
  "X-Content-Type-Options": "nosniff",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    const origin = req.headers.get("origin");
    if (origin && origin !== "https://kapay-revenue-os.pages.dev") {
      return new Response(null, { status: 403, headers: corsHeaders });
    }
    return new Response(null, { status: 204, headers: corsHeaders });
  }

  if (req.method !== "GET") return json({ error: "method_not_allowed" }, 405);

  const origin = req.headers.get("origin");
  if (origin && origin !== "https://kapay-revenue-os.pages.dev") {
    return json({ error: "origin_not_allowed" }, 403);
  }

  const url = new URL(req.url);
  const trackingId = url.pathname.split("/").filter(Boolean).at(-1) || "";
  if (!/^[A-Za-z0-9_-]{8,80}$/.test(trackingId)) {
    return json({ error: "invalid_tracking_id" }, 400);
  }

  const gatewaySecret = Deno.env.get("AFFILIATE_GATEWAY_HMAC_SECRET");
  const gatewayTimestamp = req.headers.get("x-kapay-timestamp");
  const gatewaySignature = req.headers.get("x-kapay-signature");
  if (!gatewaySecret || !await verifyAffiliateGatewayRequest(
    gatewaySecret,
    gatewayTimestamp,
    trackingId,
    gatewaySignature,
  )) {
    return json({ error: "gateway_signature_invalid" }, 401);
  }

  const projectUrl = Deno.env.get("SUPABASE_URL");
  const secretMapRaw = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (!projectUrl || !secretMapRaw) return json({ error: "tracking_unavailable" }, 503);

  let secretKey = "";
  try {
    secretKey = JSON.parse(secretMapRaw).default || "";
  } catch {
    return json({ error: "tracking_unavailable" }, 503);
  }
  if (!secretKey) return json({ error: "tracking_unavailable" }, 503);

  const apiHeaders = { apikey: secretKey, "Content-Type": "application/json" };
  const linkQuery = new URLSearchParams({
    tracking_id: `eq.${trackingId}`,
    status: "eq.active",
    select: "id,direction_id,campaign_id,offer_id,destination_url,click_id_parameter,source,medium,campaign,content,term",
    limit: "1",
  });

  let links: Array<Record<string, unknown>>;
  try {
    const response = await fetch(`${projectUrl}/rest/v1/affiliate_tracking_links?${linkQuery}`, {
      headers: apiHeaders,
    });
    if (!response.ok) return json({ error: "tracking_lookup_failed" }, 503);
    links = await response.json();
  } catch {
    return json({ error: "tracking_lookup_failed" }, 503);
  }

  const link = links[0];
  if (!link) return json({ error: "tracking_link_not_found_or_inactive" }, 404);

  let destination: URL;
  try {
    destination = new URL(String(link.destination_url || ""));
  } catch {
    return json({ error: "invalid_destination" }, 422);
  }
  if (destination.protocol !== "https:" || destination.username || destination.password) {
    return json({ error: "destination_must_be_https" }, 422);
  }

  const clickRef = crypto.randomUUID();
  const clickParameter = typeof link.click_id_parameter === "string"
    ? link.click_id_parameter
    : "";
  if (clickParameter) {
    if (!/^[A-Za-z0-9_.-]{1,40}$/.test(clickParameter)) {
      return json({ error: "invalid_click_id_parameter" }, 422);
    }
    destination.searchParams.set(clickParameter, clickRef);
  }

  const clickRow = buildAffiliateClickRow(
    {
      id: String(link.id || ""),
      direction_id: String(link.direction_id || ""),
      campaign_id: typeof link.campaign_id === "string" ? link.campaign_id : null,
      offer_id: typeof link.offer_id === "string" ? link.offer_id : null,
      source: typeof link.source === "string" ? link.source : null,
      medium: typeof link.medium === "string" ? link.medium : null,
      campaign: typeof link.campaign === "string" ? link.campaign : null,
      content: typeof link.content === "string" ? link.content : null,
      term: typeof link.term === "string" ? link.term : null,
    },
    {
      clickRef,
      referer: req.headers.get("referer"),
      userAgent: req.headers.get("user-agent"),
      countryHeader: req.headers.get("cf-ipcountry"),
    },
  );

  try {
    const response = await fetch(`${projectUrl}/rest/v1/affiliate_clicks`, {
      method: "POST",
      headers: { ...apiHeaders, Prefer: "return=minimal" },
      body: JSON.stringify(clickRow),
    });
    if (!response.ok) return json({ error: "click_record_failed" }, 503);
  } catch {
    return json({ error: "click_record_failed" }, 503);
  }

  return new Response(null, {
    status: 302,
    headers: { ...corsHeaders, Location: destination.toString() },
  });
});
