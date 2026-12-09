export interface RateLimitBinding {
  limit(input: { key: string }): Promise<{ success: boolean }>;
}

export interface Env {
  INGRESS_ENABLED?: string;
  INGRESS_TOKEN?: string;
  CLIENT_RATE_LIMITER: RateLimitBinding;
  LINK_RATE_LIMITER: RateLimitBinding;
}

const SUPABASE_FUNCTION_URL =
  "https://oliyosohbvroweyywzhf.supabase.co/functions/v1/affiliate-click";
const TRACKING_ID = /^[A-Za-z0-9_-]{8,64}$/;

function reply(message: string, status: number): Response {
  return new Response(JSON.stringify({ error: message }), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
    },
  });
}

async function privacySafeIpKey(ip: string, secret: string): Promise<string> {
  // Keyed hashing prevents a stored rate-limit key from being trivially
  // reversed by enumerating the small IPv4 address space.
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const digest = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(ip),
  );
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

function sanitizeReferer(value: string | null): string | null {
  if (!value || value.length > 2048) return null;
  try {
    const url = new URL(value);
    if (url.protocol !== "https:" && url.protocol !== "http:") return null;
    // Keep only origin and path. Query strings and fragments may contain
    // session IDs, click identifiers or other sensitive tracking values.
    return (url.origin + url.pathname).slice(0, 2048);
  } catch {
    return null;
  }
}

function upstreamError(status: number): Response {
  if (status === 404) return reply("Tracking link not found", 404);
  if (status === 400) return reply("Invalid tracking link", 400);
  if (status === 429) return reply("Too many requests", 429);
  return reply("Tracking temporarily unavailable", 503);
}

export async function handleAffiliateClickIngress(
  request: Request,
  env: Env,
  fetcher: typeof fetch = fetch,
): Promise<Response> {
  if (request.method !== "GET") return reply("Method not allowed", 405);

  const incoming = new URL(request.url);
  if (incoming.pathname !== "/r") return reply("Not found", 404);
  const tids = incoming.searchParams.getAll("tid");
  const hasUnexpectedParameter = Array.from(incoming.searchParams.keys())
    .some((key) => key !== "tid");
  if (hasUnexpectedParameter || tids.length !== 1 || !TRACKING_ID.test(tids[0])) {
    return reply("Invalid tracking link", 400);
  }
  const trackingId = tids[0];

  // The route remains inert until a staged end-to-end verification is approved.
  if (env.INGRESS_ENABLED !== "true" || !env.INGRESS_TOKEN) {
    return reply("Tracking is not enabled", 503);
  }

  const ip = request.headers.get("cf-connecting-ip");
  if (!ip || ip.length > 64) return reply("Tracking temporarily unavailable", 503);

  try {
    const ipKey = await privacySafeIpKey(ip, env.INGRESS_TOKEN);
    const [clientLimit, linkLimit] = await Promise.all([
      env.CLIENT_RATE_LIMITER.limit({ key: ipKey }),
      env.LINK_RATE_LIMITER.limit({ key: trackingId }),
    ]);
    if (!clientLimit.success || !linkLimit.success) {
      return reply("Too many requests", 429);
    }
  } catch {
    // Fail closed if the configured abuse-control binding is unavailable.
    return reply("Tracking temporarily unavailable", 503);
  }

  const upstreamUrl = new URL(SUPABASE_FUNCTION_URL);
  upstreamUrl.searchParams.set("tid", trackingId);
  const headers = new Headers({
    "x-kapay-ingress-token": env.INGRESS_TOKEN,
    "accept": "application/json",
  });

  const userAgent = request.headers.get("user-agent");
  if (userAgent) headers.set("user-agent", userAgent.slice(0, 512));
  const referer = sanitizeReferer(request.headers.get("referer"));
  if (referer) headers.set("referer", referer);

  let upstream: Response;
  try {
    upstream = await fetcher(upstreamUrl, {
      method: "GET",
      headers,
      redirect: "manual",
      signal: AbortSignal.timeout(9000),
    });
  } catch {
    return reply("Tracking temporarily unavailable", 503);
  }

  if (upstream.status !== 302) return upstreamError(upstream.status);

  const location = upstream.headers.get("location");
  if (!location) return reply("Tracking temporarily unavailable", 503);
  let target: URL;
  try {
    target = new URL(location);
  } catch {
    return reply("Tracking temporarily unavailable", 503);
  }
  if (target.protocol !== "https:" || target.username || target.password) {
    return reply("Tracking temporarily unavailable", 503);
  }

  return new Response(null, {
    status: 302,
    headers: {
      "Location": target.toString(),
      "Cache-Control": "no-store",
      "Referrer-Policy": "no-referrer",
      "X-Robots-Tag": "noindex, nofollow",
    },
  });
}

export default {
  fetch(request: Request, env: Env): Promise<Response> {
    return handleAffiliateClickIngress(request, env);
  },
};
