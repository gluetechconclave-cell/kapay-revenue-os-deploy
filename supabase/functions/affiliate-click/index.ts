import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import {
  buildSafeRedirectUrl,
  constantTimeEqual,
  normalizeClickMetadata,
  parseTrackingId,
} from "../_shared/affiliate-click-core.ts";

type TrackingLink = {
  id: string;
  tracking_id: string;
  destination_url: string;
  click_id_parameter: string | null;
  status: string;
};

const json = (message: string, status: number) =>
  new Response(JSON.stringify({ error: message }), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });

function getSupabaseSecret(): string {
  const named = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (named) {
    try {
      const keys = JSON.parse(named);
      if (typeof keys?.default === "string" && keys.default) return keys.default;
    } catch { /* continue to compatible legacy variables */ }
  }
  return Deno.env.get("SUPABASE_SECRET_KEY") ||
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
}

Deno.serve(async (req: Request) => {
  if (req.method !== "GET") return json("Method not allowed", 405);

  // Inert until a trusted Cloudflare ingress Worker, rate limiting,
  // staging schema validation and secrets are verified.
  if (Deno.env.get("AFFILIATE_CLICK_INGESTION_ENABLED") !== "true") {
    return json("Click tracking is not enabled", 503);
  }

  const ingressToken = Deno.env.get("AFFILIATE_CLICK_INGRESS_TOKEN") || "";
  const suppliedToken = req.headers.get("x-kapay-ingress-token") || "";
  if (!ingressToken || !constantTimeEqual(ingressToken, suppliedToken)) {
    return json("Not found", 404);
  }

  const trackingId = parseTrackingId(new URL(req.url));
  if (!trackingId) return json("Invalid tracking link", 400);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
  const supabaseSecret = getSupabaseSecret();
  if (!supabaseUrl || !supabaseSecret) {
    console.error("Affiliate click ingestion is missing server configuration");
    return json("Tracking temporarily unavailable", 503);
  }

  let base: URL;
  try {
    base = new URL(supabaseUrl);
    if (base.protocol !== "https:") throw new Error("https required");
  } catch {
    console.error("Affiliate click ingestion has invalid Supabase URL configuration");
    return json("Tracking temporarily unavailable", 503);
  }

  const headers = { apikey: supabaseSecret, "Content-Type": "application/json" };
  const lookupUrl = new URL("/rest/v1/affiliate_tracking_links", base);
  lookupUrl.search = new URLSearchParams({
    tracking_id: "eq." + trackingId,
    status: "eq.active",
    select: "id,tracking_id,destination_url,click_id_parameter,status",
    limit: "1",
  }).toString();

  let links: TrackingLink[];
  try {
    const response = await fetch(lookupUrl, {
      headers,
      signal: AbortSignal.timeout(7000),
    });
    if (!response.ok) {
      console.error("Affiliate tracking-link lookup failed", response.status);
      return json("Tracking temporarily unavailable", 503);
    }
    links = await response.json();
  } catch {
    return json("Tracking temporarily unavailable", 503);
  }

  const link = links[0];
  if (!link || link.status !== "active") return json("Tracking link not found", 404);

  const clickRef = crypto.randomUUID();
  let destination: URL;
  try {
    destination = buildSafeRedirectUrl(
      link.destination_url,
      link.click_id_parameter,
      clickRef,
    );
  } catch (error) {
    console.error("Affiliate tracking link has an unsafe destination", String(error));
    return json("Tracking link is unavailable", 503);
  }

  const metadata = normalizeClickMetadata(
    req.headers.get("user-agent"),
    req.headers.get("referer"),
  );
  try {
    const saved = await fetch(new URL("/rest/v1/affiliate_clicks", base), {
      method: "POST",
      headers: { ...headers, Prefer: "return=minimal" },
      body: JSON.stringify({
        tracking_link_id: link.id,
        click_ref: clickRef,
        country_code: metadata.country_code,
        device_type: metadata.device_type,
        referrer_host: metadata.referrer_host,
        landing_path: metadata.landing_path,
      }),
      signal: AbortSignal.timeout(8000),
    });
    if (!saved.ok) {
      console.error("Affiliate click event insert failed", saved.status);
      return json("Tracking temporarily unavailable", 503);
    }
  } catch {
    return json("Tracking temporarily unavailable", 503);
  }

  return new Response(null, {
    status: 302,
    headers: {
      Location: destination.toString(),
      "Cache-Control": "no-store",
      "Referrer-Policy": "no-referrer",
      "X-Robots-Tag": "noindex, nofollow",
    },
  });
});
