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

const clip = (value: string | null, max = 180) =>
  value ? value.trim().slice(0, max) : null;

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

  const referer = req.headers.get("referer");
  let referrerHost: string | null = null;
  let landingPath: string | null = null;
  if (referer) {
    try {
      const ref = new URL(referer);
      referrerHost = clip(ref.hostname, 120);
      landingPath = clip(ref.pathname, 300);
    } catch {
      // Ignore malformed referrer values.
    }
  }

  const userAgent = req.headers.get("user-agent") || "";
  const deviceType = /mobile|android|iphone/i.test(userAgent)
    ? "mobile"
    : /tablet|ipad/i.test(userAgent) ? "tablet" : "desktop";
  const country = req.headers.get("cf-ipcountry") || "";
  const params = url.searchParams;
  const clickRow = {
    direction_id: link.direction_id,
    campaign_id: link.campaign_id || null,
    offer_id: link.offer_id || null,
    click_ref: clickRef,
    source: clip(params.get("utm_source"), 120) || clip(String(link.source || ""), 120),
    medium: clip(params.get("utm_medium"), 120) || clip(String(link.medium || ""), 120),
    campaign: clip(params.get("utm_campaign"), 160) || clip(String(link.campaign || ""), 160),
    content: clip(params.get("utm_content"), 160) || clip(String(link.content || ""), 160),
    term: clip(params.get("utm_term"), 160) || clip(String(link.term || ""), 160),
    country_code: /^[A-Z]{2}$/.test(country) ? country : null,
    device_type: deviceType,
    landing_path: landingPath,
    referrer_host: referrerHost,
    is_test: false,
  };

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
